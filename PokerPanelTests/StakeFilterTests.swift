import Foundation
import PokerCore
import Testing
@testable import PokerPanel

@Suite("Filtro de limite")
struct StakeFilterTests {
    static let nl10 = Stake(bigBlindCents: 10)
    static let nl25 = Stake(bigBlindCents: 25)
    static let all = ReportPeriod.all.range()

    /// As 258 mãos de NL10 e 4 mãos reais de NL25.
    /// - Parameter mixed: põe as mãos de NL25 dentro da sessão de NL10 de 19/12 (só o horário muda).
    private func importer(mixed: Bool = false) async throws -> HandImporter {
        let importer = try await AppFixtures.makeImporter()
        for name in AppFixtures.sessionFiles {
            _ = try await importer.importText(try AppFixtures.text(name), parser: AppFixtures.parser)
        }
        var text = try AppFixtures.text("nl25-hands-2023")
        if mixed { text = text.replacingOccurrences(of: "2023/03/13 14:", with: "2026/12/19 11:") }
        _ = try await importer.importText(text, parser: AppFixtures.parser)
        return importer
    }

    @Test func consultasSeparamOsLimites() async throws {
        let importer = try await importer()
        #expect(try await importer.availableStakes() == [Self.nl10, Self.nl25])

        let everything = try await importer.dashboard(in: Self.all)
        #expect(everything.counts["hands"] == 262)
        #expect(everything.countsByStake[Self.nl10]?["hands"] == 258)
        #expect(everything.countsByStake[Self.nl25]?["hands"] == 4)

        let filtered = try await importer.dashboard(in: Self.all, stake: Self.nl25)
        #expect(Array(filtered.countsByStake.keys) == [Self.nl25])
        #expect(filtered.curve.points.last?.hand == 4)
        #expect(abs(filtered.counts.sum("net_usd") - 0.19) < 0.001) // -0,25 +1,10 -1,28 +0,62

        let hands = try await importer.hands(in: Self.all, stake: Self.nl25, filter: HandFilter())
        #expect(hands.total == 4)
        #expect(hands.rows.allSatisfy { $0.bigBlindCents == 25 })
        #expect(try await importer.hands(in: Self.all, filter: HandFilter()).total == 262)

        let keyHands = try await importer.coachKeyHands(in: Self.all, stake: Self.nl25, parser: AppFixtures.parser)
        #expect(!keyHands.isEmpty)
        #expect(keyHands.allSatisfy { Stake($0) == Self.nl25 })
    }

    @Test func ultimoDiaJogadoSegueOLimite() async throws {
        let importer = try await importer()
        let last = try #require(try await importer.lastSessionSpan())
        let lastNL25 = try #require(try await importer.lastSessionSpan(stake: Self.nl25))
        #expect(lastNL25.upperBound < last.lowerBound)
        #expect(try await importer.lastSessionSpan(stake: Self.nl10) == last)
    }

    @Test func sessaoMistaEntraInteiraNoFiltro() async throws {
        let importer = try await importer(mixed: true)
        let sessions = try await importer.sessions(in: Self.all)
        #expect(sessions.count == 3)
        let mixed = try #require(sessions.first { $0.stakes.count > 1 })
        #expect(mixed.stakes == [Self.nl10, Self.nl25])

        #expect(try await importer.sessions(in: Self.all, stake: Self.nl10).count == 3)
        let withNL25 = try await importer.sessions(in: Self.all, stake: Self.nl25)
        #expect(withNL25.map(\.key) == [mixed.key])
        #expect(withNL25.first?.handCount == mixed.handCount)

        // Mesma faixa de referência: sem mistura, mas com o resultado de cada limite.
        let data = try await importer.dashboard(in: mixed.start...mixed.end)
        let snapshot = DashboardSnapshot(countsByStake: data.countsByStake)
        #expect(snapshot.hands == mixed.handCount)
        #expect(snapshot.stakeResults.map(\.stake) == [Self.nl10, Self.nl25])
        #expect(!snapshot.reference.isBlended)
    }

    @Test func perfilUsaAReferenciaDosLimitesJogados() async throws {
        let profile = try await importer().profile()
        #expect(profile.recentReference.stakes.map(\.stake) == [Self.nl10, Self.nl25])
        #expect(profile.recentCounts["hands"] == 262)
    }

    @Test func nomeDaReferencia() {
        #expect(BenchmarkSet(tier: .low).displayName == "NL10–NL25")
        var nl10 = StatCounts(), nl50 = StatCounts()
        nl10.increment("hands", by: 100)
        nl50.increment("hands", by: 100)
        let blended = BenchmarkSet(countsByStake: [Self.nl10: nl10, Stake(bigBlindCents: 50): nl50])
        #expect(blended.isBlended)
        #expect(blended.displayName == "NL10–NL25 + NL50–NL100")
    }
}
