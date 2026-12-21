/// Limite de uma mão, pelo big blind em centavos. "NL10" = big blind de US$ 0,10 (100bb = US$ 10).
public struct Stake: Hashable, Sendable, Comparable, Codable {
    public let bigBlindCents: Int

    public init(bigBlindCents: Int) { self.bigBlindCents = bigBlindCents }

    public init(_ hand: ParsedHand) { self.init(bigBlindCents: Int(hand.bigBlind.value)) }

    public var name: String { "NL\(bigBlindCents)" }
    public var tier: StakeTier { StakeTier(bigBlindCents: bigBlindCents) }

    public static func < (lhs: Stake, rhs: Stake) -> Bool { lhs.bigBlindCents < rhs.bigBlindCents }
}

/// Faixa de limites que divide a mesma tabela de referência (6-max).
public enum StakeTier: String, CaseIterable, Hashable, Sendable, Codable {
    /// NL2 a NL5.
    case micro
    /// NL10 a NL25.
    case low
    /// NL50 a NL100.
    case mid
    /// NL200 ou mais.
    case high

    /// Cortes contínuos, para blinds fora do padrão (NL4, NL20...) também caírem numa faixa.
    public init(bigBlindCents: Int) {
        switch bigBlindCents {
        case ...5: self = .micro
        case ...25: self = .low
        case ...100: self = .mid
        default: self = .high
        }
    }

    /// Referência por `Stat.id`. Só VPIP, PFR, 3bet e bb/100 variam: nos vencedores do GG o resto fica
    /// praticamente igual de NL25 a NL500 (Bluffaces MDA, 6-max, dezembro de 2026). Não há dado aberto por
    /// limite para steal e BB fold vs steal, nem abaixo de NL25.
    public var benchmarks: [String: Benchmark] { Self.tables[self] ?? [:] }

    private static let tables: [StakeTier: [String: Benchmark]] =
        Dictionary(uniqueKeysWithValues: allCases.map { ($0, common.merging($0.specific) { _, own in own }) })

    private static let common: [String: Benchmark] = [
        Stat.foldToThreeBet.id: Benchmark(0.52...0.65, redBelow: 0.45, redAbove: 0.70),
        Stat.fourBet.id: Benchmark(0.02...0.035, redBelow: 0.01, redAbove: 0.05),
        Stat.steal.id: Benchmark(0.35...0.45, redBelow: 0.28),
        Stat.bbFoldVsSteal.id: Benchmark(0.45...0.55, redAbove: 0.65),
        Stat.cbetFlop.id: Benchmark(0.55...0.70, redBelow: 0.45, redAbove: 0.80),
        Stat.cbetTurn.id: Benchmark(0.40...0.55, redBelow: 0.30),
        Stat.cbetRiver.id: Benchmark(0.45...0.57, redBelow: 0.35),
        Stat.foldToCbetFlop.id: Benchmark(0.40...0.55, redAbove: 0.60),
        Stat.wtsd.id: Benchmark(0.26...0.30, redBelow: 0.23, redAbove: 0.33),
        Stat.wsd.id: Benchmark(0.52...0.59, redBelow: 0.48),
        Stat.aggressionFactor.id: Benchmark(2.5...3.5, redBelow: 1.8),
    ]

    private var specific: [String: Benchmark] {
        switch self {
        case .micro: Self.preflop(bbPer100: 4...10)
        case .low: Self.preflop(bbPer100: 3...8)
        case .mid: [
            Stat.vpip.id: Benchmark(0.22...0.27, redBelow: 0.18, redAbove: 0.30),
            Stat.pfr.id: Benchmark(0.18...0.23),
            Stat.threeBet.id: Benchmark(0.07...0.11, redBelow: 0.05, redAbove: 0.13),
            Stat.bbPer100.id: Benchmark(2...5),
        ]
        case .high: [
            Stat.vpip.id: Benchmark(0.22...0.28, redBelow: 0.19, redAbove: 0.31),
            Stat.pfr.id: Benchmark(0.18...0.24),
            Stat.threeBet.id: Benchmark(0.08...0.12, redBelow: 0.06, redAbove: 0.14),
            Stat.bbPer100.id: Benchmark(1...4),
        ]
        }
    }

    /// Pré-flop de NL2 a NL25: a mesma tabela, só o winrate esperado muda.
    private static func preflop(bbPer100: ClosedRange<Double>) -> [String: Benchmark] {
        [
            Stat.vpip.id: Benchmark(0.21...0.27, redBelow: 0.18, redAbove: 0.30),
            Stat.pfr.id: Benchmark(0.17...0.23),
            Stat.threeBet.id: Benchmark(0.06...0.10, redBelow: 0.04, redAbove: 0.12),
            Stat.bbPer100.id: Benchmark(bbPer100),
        ]
    }
}

/// Referência de um recorte de mãos: a tabela de uma faixa ou a mistura das faixas jogadas.
///
/// O peso de cada faixa é a amostra da própria stat (chances de 3bet para o 3bet, flops vistos para o WTSD),
/// não o total de mãos. A stat agregada é essa mesma média ponderada, então quem está na faixa em cada limite
/// está na faixa no total. O inverso não vale: dois desvios opostos podem se cancelar.
public struct BenchmarkSet: Hashable, Sendable {
    public struct StakeShare: Hashable, Sendable {
        public let stake: Stake
        public let hands: Int
    }

    public let benchmarks: [String: Benchmark]
    /// Limites com mãos no recorte, do menor para o maior. Vazio quando a referência é a tabela de uma faixa.
    public let stakes: [StakeShare]
    /// Faixas que entraram na referência.
    public let tiers: [StakeTier]

    public subscript(_ stat: Stat) -> Benchmark? { benchmarks[stat.id] }
    /// Mais de uma tabela misturada.
    public var isBlended: Bool { tiers.count > 1 }

    /// NL10 a NL25: usada quando o recorte não informa os limites.
    public static let standard = BenchmarkSet(tier: .low)

    public init(tier: StakeTier) {
        benchmarks = tier.benchmarks
        stakes = []
        tiers = [tier]
    }

    public init(countsByStake: [Stake: StatCounts]) {
        let played = countsByStake.filter { $0.value["hands"] > 0 }
        guard !played.isEmpty else { self = .standard; return }
        stakes = played.map { StakeShare(stake: $0.key, hands: $0.value["hands"]) }.sorted { $0.stake < $1.stake }
        let byTier = Dictionary(grouping: played, by: { $0.key.tier }).mapValues { $0.map(\.value).merged() }
        let tiers = StakeTier.allCases.filter { byTier[$0] != nil }
        self.tiers = tiers
        if tiers.count == 1 {
            benchmarks = tiers[0].benchmarks
            return
        }
        var blended: [String: Benchmark] = [:]
        for stat in Stat.v0 {
            let samples = tiers.map { stat.sampleSize(in: byTier[$0] ?? .empty) }
            // Sem amostra da stat em nenhuma faixa: pesa pelas mãos, só para ter um alvo a mostrar.
            let weights = samples.contains { $0 > 0 } ? samples : tiers.map { byTier[$0]?["hands"] ?? 0 }
            let parts = zip(tiers, weights).compactMap { tier, weight in
                tier.benchmarks[stat.id].map { (benchmark: $0, weight: Double(weight)) }
            }
            blended[stat.id] = Benchmark.blend(parts.filter { $0.weight > 0 })
        }
        benchmarks = blended
    }

    /// bb/100 que separa "normal" de "reg" (piso) e "reg" de "shark" (teto), com 1 casa.
    public var winRateCuts: ClosedRange<Double> {
        guard let target = self[.bbPer100]?.target else { return PlayerClassifier.standardWinRateCuts }
        func round(_ value: Double) -> Double { (value * 10).rounded() / 10 }
        return round(target.lowerBound)...round(target.upperBound)
    }
}

extension Benchmark {
    /// Média ponderada dos limites. Tabelas iguais voltam intactas (sem ruído de ponto flutuante).
    static func blend(_ parts: [(benchmark: Benchmark, weight: Double)]) -> Benchmark? {
        guard let first = parts.first?.benchmark else { return nil }
        if parts.allSatisfy({ $0.benchmark == first }) { return first }
        let total = parts.reduce(0) { $0 + $1.weight }
        func mean(_ value: (Benchmark) -> Double) -> Double {
            parts.reduce(0) { $0 + value($1.benchmark) * $1.weight } / total
        }
        /// Só existe corte na mistura se todas as faixas tiverem o corte.
        func optionalMean(_ value: (Benchmark) -> Double?) -> Double? {
            parts.allSatisfy { value($0.benchmark) != nil } ? mean { value($0) ?? 0 } : nil
        }
        return Benchmark(mean(\.target.lowerBound)...mean(\.target.upperBound),
                         redBelow: optionalMean(\.redBelow), redAbove: optionalMean(\.redAbove))
    }
}
