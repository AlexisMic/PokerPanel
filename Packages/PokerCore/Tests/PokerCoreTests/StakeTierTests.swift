import Foundation
import Testing
@testable import PokerCore

@Suite("Referências por limite")
struct StakeTierTests {
    static let nl10 = Stake(bigBlindCents: 10), nl25 = Stake(bigBlindCents: 25)
    static let nl50 = Stake(bigBlindCents: 50), nl200 = Stake(bigBlindCents: 200)

    @Test(arguments: [
        (2, StakeTier.micro), (4, .micro), (5, .micro), (10, .low), (20, .low), (25, .low),
        (50, .mid), (100, .mid), (200, .high), (1_000, .high),
    ])
    func faixaPeloBigBlind(cents: Int, tier: StakeTier) {
        #expect(Stake(bigBlindCents: cents).tier == tier)
        #expect(Stake(bigBlindCents: cents).name == "NL\(cents)")
    }

    @Test(arguments: StakeTier.allCases)
    func tabelaCompletaECoerente(tier: StakeTier) throws {
        for stat in Stat.v0 {
            let benchmark = try #require(tier.benchmarks[stat.id], "\(tier) sem \(stat.id)")
            if let red = benchmark.redBelow { #expect(red < benchmark.target.lowerBound) }
            if let red = benchmark.redAbove { #expect(red > benchmark.target.upperBound) }
        }
    }

    /// Só estas quatro stats variam por limite (o resto não tem dado que justifique).
    @Test func soQuatroStatsVariam() {
        let varying = Stat.v0.filter { stat in Set(StakeTier.allCases.map { $0.benchmarks[stat.id] }).count > 1 }
        #expect(Set(varying.map(\.id)) == [Stat.vpip.id, Stat.pfr.id, Stat.threeBet.id, Stat.bbPer100.id])
    }

    /// NL10 continua com a tabela de antes; só c-bet river e W$SD mudaram.
    @Test func nl10MantemAsFaixasAnteriores() {
        let before: [String: Benchmark] = [
            "vpip": Benchmark(0.21...0.27, redBelow: 0.18, redAbove: 0.30), "pfr": Benchmark(0.17...0.23),
            "3bet": Benchmark(0.06...0.10, redBelow: 0.04, redAbove: 0.12),
            "fold_to_3bet": Benchmark(0.52...0.65, redBelow: 0.45, redAbove: 0.70),
            "4bet": Benchmark(0.02...0.035, redBelow: 0.01, redAbove: 0.05),
            "steal": Benchmark(0.35...0.45, redBelow: 0.28), "bb_fold_vs_steal": Benchmark(0.45...0.55, redAbove: 0.65),
            "cbet_flop": Benchmark(0.55...0.70, redBelow: 0.45, redAbove: 0.80),
            "cbet_turn": Benchmark(0.40...0.55, redBelow: 0.30),
            "fold_to_cbet_flop": Benchmark(0.40...0.55, redAbove: 0.60),
            "wtsd": Benchmark(0.26...0.30, redBelow: 0.23, redAbove: 0.33),
            "af": Benchmark(2.5...3.5, redBelow: 1.8), "bb100": Benchmark(3...8),
        ]
        for (id, benchmark) in before { #expect(Self.nl10.tier.benchmarks[id] == benchmark, "\(id)") }
        #expect(Set(StakeTier.low.benchmarks.keys).subtracting(before.keys) == ["cbet_river", "wsd"])
        #expect(BenchmarkSet.standard.winRateCuts == PlayerClassifier.standardWinRateCuts)
    }

    @Test func umaFaixaSoDevolveAPropriaTabela() {
        let set = BenchmarkSet(countsByStake: [Self.nl10: Self.counts(hands: 700), Self.nl25: Self.counts(hands: 300)])
        #expect(!set.isBlended)
        #expect(set.benchmarks == StakeTier.low.benchmarks)
        #expect(set.stakes.map(\.stake.name) == ["NL10", "NL25"] && set.stakes.map(\.hands) == [700, 300])
        #expect(BenchmarkSet(countsByStake: [:]) == .standard)
        #expect(BenchmarkSet(countsByStake: [Self.nl200: .empty]) == .standard)
    }

    /// O peso é a chance de 3bet em cada limite, não o número de mãos.
    @Test func misturaPesaPelasOportunidades() throws {
        let set = BenchmarkSet(countsByStake: [
            Self.nl10: Self.counts(hands: 500, ["3bet_opp": 80]), Self.nl50: Self.counts(hands: 500, ["3bet_opp": 20]),
        ])
        #expect(set.isBlended && set.tiers == [.low, .mid])
        let threeBet = try #require(set[.threeBet])
        #expect(abs(threeBet.target.lowerBound - 0.062) < 1e-9 && abs(threeBet.target.upperBound - 0.102) < 1e-9)
        #expect(abs(try #require(threeBet.redBelow) - 0.042) < 1e-9)
        #expect(abs(try #require(set[.vpip]).target.lowerBound - 0.215) < 1e-9) // 50/50 em mãos
        #expect(set[.wtsd] == StakeTier.low.benchmarks["wtsd"]) // igual nas duas: sem ruído
        #expect(set[.pfr]?.redBelow == nil)
        #expect(set.winRateCuts == 2.5...6.5)
    }

    @Test func statSemAmostraAindaTemFaixa() {
        let set = BenchmarkSet(countsByStake: [Self.nl10: Self.counts(hands: 100), Self.nl200: Self.counts(hands: 100)])
        #expect(Stat.v0.allSatisfy { set[$0] != nil })
        #expect(abs((set[.threeBet]?.target.lowerBound ?? 0) - 0.07) < 1e-9)
    }

    /// Na faixa em cada limite ⇒ na faixa no total, para qualquer proporção.
    @Test func naFaixaEmCadaLimiteFicaNaFaixaNoTotal() {
        var generator = SystemRandomNumberGenerator()
        for _ in 0..<500 {
            var byStake: [Stake: StatCounts] = [:]
            for stake in [Self.nl10, Self.nl50, Self.nl200] {
                let opportunities = Int.random(in: 100...5_000, using: &generator)
                let target = stake.tier.benchmarks[Stat.threeBet.id]!.target
                let low = Int((target.lowerBound * Double(opportunities)).rounded(.up)) + 1
                let high = Int((target.upperBound * Double(opportunities)).rounded(.down)) - 1
                byStake[stake] = Self.counts(hands: Int.random(in: 1...9_000, using: &generator),
                                             ["3bet_opp": opportunities, "3bet": Int.random(in: low...max(low, high), using: &generator)])
            }
            #expect(DashboardSnapshot(countsByStake: byStake).reading(.threeBet)?.verdict == .inRange)
        }
    }

    // MARK: Perfil

    @Test func cortesDeNivelSeguemOLimite() {
        let counts = PlayerProfileTests.counts(hands: 60_000, vpip: 0.24, pfr: 0.20, evPer100: 5)
        func level(_ tier: StakeTier) -> PlayerExperience {
            PlayerClassifier.experience(for: counts, stdDevPer100: 40, reference: BenchmarkSet(tier: tier)).level
        }
        #expect(level(.low) == .reg)
        #expect(level(.high) == .shark) // 5 bb/100 em NL200 passa do teto de 4
        let next = PlayerClassifier.experience(for: PlayerProfileTests.counts(hands: 60_000, vpip: 0.24, pfr: 0.20, evPer100: 2),
                                               reference: BenchmarkSet(tier: .mid)).toNextLevel
        #expect(next.contains(.evBBPer100(atLeast: 5)))
    }

    // MARK: Coach

    static func export(_ byStake: [Stake: StatCounts]) -> CoachExport {
        CoachExport(snapshot: DashboardSnapshot(countsByStake: byStake), sessions: 1, period: "P",
                    start: .distantPast, end: .distantPast, keyHands: [])
    }

    @Test func exportLevaOsLimites() throws {
        let single = Self.export([Self.nl50: Self.counts(hands: 1_000)])
        #expect(single.stakes == "NL50 6-max" && single.stakeHands == nil)
        #expect(single.stats.first { $0.id == "vpip" }?.target == "22-27%")
        let mixed = Self.export([Self.nl10: Self.counts(hands: 800), Self.nl50: Self.counts(hands: 200)])
        #expect(mixed.stakes == "NL10 + NL50 6-max")
        #expect(mixed.stakeHands?.map(\.hands) == [800, 200])
        #expect(mixed.stats.first { $0.id == "vpip" }?.target == "21.2-27%")
        #expect(mixed.stats.first { $0.id == "vpip" }?.targetRange == 21.2...27)
        #expect(try JSONDecoder().decode(CoachExport.self, from: Data(mixed.jsonString().utf8)) == mixed)
    }

    /// O prompt é igual em qualquer limite: faixas e notas do pool só no export.
    @Test func promptNaoCitaLimiteNemFaixa() throws {
        #expect(!CoachPrompt.system.contains("NL"))
        for benchmark in ["21-27", "17-23", "52-65", "45-57", "52-59"] {
            #expect(!CoachPrompt.system.contains(benchmark))
        }
        #expect(Set(StakeTier.allCases.map(\.poolNote)).count == StakeTier.allCases.count)
        let single = Self.export([Self.nl10: Self.counts(hands: 800), Self.nl25: Self.counts(hands: 200)])
        #expect(single.poolNotes == [StakeTier.low.poolNote])
        let mixed = Self.export([Self.nl10: Self.counts(hands: 800), Self.nl200: Self.counts(hands: 200)])
        #expect(mixed.poolNotes == [StakeTier.low.poolNote, StakeTier.high.poolNote])
    }

    /// Relatório salvo antes do campo continua abrindo.
    @Test func exportSemNotasDoPoolAbre() throws {
        let export = Self.export([Self.nl10: Self.counts(hands: 800)])
        var object = try #require(JSONSerialization.jsonObject(with: Data(export.jsonString().utf8)) as? [String: Any])
        #expect(object.removeValue(forKey: "poolNotes") != nil)
        let old = try JSONDecoder().decode(CoachExport.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(old.poolNotes == nil && old.stats == export.stats)
    }

    /// Todo alvo que o export escreve volta igual em números (é dele que o verificador lê).
    @Test(arguments: StakeTier.allCases)
    func alvoDoExportIdaEVolta(tier: StakeTier) throws {
        let snapshot = DashboardSnapshot(counts: Self.counts(hands: 1_000), reference: BenchmarkSet(tier: tier))
        let export = CoachExport(snapshot: snapshot, sessions: 1, period: "P", start: .distantPast, end: .distantPast, keyHands: [])
        for stat in LeakKey.trackedStats {
            let read = try #require(export.target(for: .stat(stat, .high)), "\(stat.id)")
            let table = try #require(tier.benchmarks[stat.id]).target
            #expect(abs(read.lowerBound - table.lowerBound) < 1e-9 && abs(read.upperBound - table.upperBound) < 1e-9)
        }
    }

    /// 3bet de 7% é leak em NL200 (alvo 8-12) e não é em NL10 (alvo 6-10).
    @Test func verificadorUsaAFaixaDoExport() throws {
        let counts = Self.counts(hands: 5_000, ["3bet_opp": 1_000, "3bet": 70])
        let advice = try CoachVerifierTests.advice(leaks: [CoachVerifierTests.leak("3bet_low")])
        let high = CoachVerifier.verify(advice, export: Self.export([Self.nl200: counts])).leakChecks.first
        #expect(high?.issues == [] && high?.target == "8-12%")
        let low = CoachVerifier.verify(advice, export: Self.export([Self.nl10: counts])).leakChecks.first
        #expect(low?.issues == [.statInRange])
    }

    /// Relatório de antes da mudança: continua julgado pela faixa que está escrita nele.
    @Test func relatorioAntigoMantemOSelo() throws {
        let json = Self.export([Self.nl10: Self.counts(hands: 5_000, ["wtsd": 1_000, "wsd": 510])]).jsonString()
            .replacingOccurrences(of: #""schema":4"#, with: #""schema":3"#)
            .replacingOccurrences(of: #""target":"52-59%""#, with: #""target":"50-55%""#)
        #expect(json.contains("50-55%"))
        let old = try JSONDecoder().decode(CoachExport.self, from: Data(json.utf8))
        let advice = try CoachVerifierTests.advice(leaks: [CoachVerifierTests.leak("wsd_low")])
        #expect(CoachVerifier.verify(advice, export: old).leakChecks.first?.issues == [.statInRange])
    }

    @Test func progressoComparaComAFaixaDaEpoca() {
        let key = LeakKey.stat(.threeBet, .low)
        // Era 5% em NL10 (alvo 6-10): faltava 1 ponto. Agora 7% em NL200 (alvo 8-12): ainda falta 1 ponto.
        let now = Self.counts(hands: 5_000, ["3bet_opp": 1_000, "3bet": 70])
        let progress = LeakProgress.evaluate(key: key, then: 0.05, thenTarget: 0.06...0.10, current: now,
                                             reference: BenchmarkSet(tier: .high))
        #expect(progress?.trend == .unchanged)
        #expect(LeakProgress.evaluate(key: key, then: 0.05, current: now)?.trend == .resolved)
    }

    // MARK: Mãos reais

    @Test func fixturesNL10IdenticasComESemLimite() {
        let hands = CoachTests.hands
        let byStake = Dictionary(grouping: hands, by: { Stake($0) }).mapValues { $0.map { HandFacts.extract(from: $0) }.merged() }
        #expect(Set(byStake.keys) == [Self.nl10])
        let split = DashboardSnapshot(countsByStake: byStake), plain = DashboardSnapshot(counts: DashboardTests.counts)
        #expect(split.readings.map(\.benchmark) == plain.readings.map(\.benchmark))
        #expect(split.readings.map(\.verdict) == plain.readings.map(\.verdict))
        #expect(split.hands == 258)
    }

    @Test func resultadoPorLimiteSomaOTotal() throws {
        let nl10 = PlayerProfileTests.counts(hands: 4_000, vpip: 0.24, pfr: 0.20, evPer100: 5)
        // VPIP 18,5%: red flag em NL200 (abaixo de 19) e não em NL10 (abaixo de 18).
        let tight = PlayerProfileTests.counts(hands: 1_000, vpip: 0.185, pfr: 0.18, evPer100: -10)
        let snapshot = DashboardSnapshot(countsByStake: [Self.nl200: tight, Self.nl10: nl10, Self.nl50: .empty])
        #expect(snapshot.stakeResults.map(\.stake) == [Self.nl10, Self.nl200])
        #expect(snapshot.stakeResults.map(\.hands).reduce(0, +) == snapshot.hands)
        #expect(abs(snapshot.stakeResults.map(\.netBB).reduce(0, +) - snapshot.netBB) < 1e-6)
        #expect(snapshot.stakeResults[0].redFlags.isEmpty)
        #expect(snapshot.stakeResults[1].redFlags.map(\.id) == [Stat.vpip.id])
        #expect(abs(try #require(snapshot.stakeResults[1].evBBPer100) + 10) < 1e-9)
        #expect(DashboardSnapshot(counts: nl10).stakeResults.isEmpty)
    }

    @Test func maosReaisDeNL25UsamATabelaDoLimite() throws {
        let hands = Fixtures.parser.parse(try Fixtures.text("stakes/nl25-hands-2023.txt")).hands
        #expect(hands.count == 4)
        #expect(hands.allSatisfy { $0.warnings.isEmpty && Stake($0) == Self.nl25 })
        // -0,25 +1,10 -1,28 +0,62
        #expect(hands.map { $0.net(for: "Hero").value }.reduce(0, +) == 19)
    }

    @Test func mesasComSeteOuMaisSaoContadas() {
        let counts = Self.counts(hands: 10, ["hands_tablesize|6": 7, "hands_tablesize|7": 2, "hands_tablesize|9": 1])
        #expect(DashboardSnapshot(counts: counts).fullRingHands == 3)
    }

    static func counts(hands: Int, _ extra: [String: Int] = [:]) -> StatCounts {
        StatCounts(counts: extra.merging(["hands": hands]) { own, _ in own }, sums: [:])
    }
}
