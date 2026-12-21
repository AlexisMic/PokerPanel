/// Faixa de referência de uma stat em 6-max. As tabelas por limite ficam em `StakeTier`.
/// Porcentagens em fração (0.21 = 21%); AF e bb/100 em valor bruto.
public struct Benchmark: Hashable, Sendable {
    public enum Verdict: Hashable, Sendable {
        case inRange, outOfRange, redFlag
    }

    /// Faixa de quem ganha no limite.
    public let target: ClosedRange<Double>
    /// Abaixo disso é red flag.
    public let redBelow: Double?
    /// Acima disso é red flag.
    public let redAbove: Double?

    public init(_ target: ClosedRange<Double>, redBelow: Double? = nil, redAbove: Double? = nil) {
        self.target = target
        self.redBelow = redBelow
        self.redAbove = redAbove
    }

    public func verdict(for value: Double) -> Verdict {
        if let redBelow, value < redBelow { return .redFlag }
        if let redAbove, value > redAbove { return .redFlag }
        return target.contains(value) ? .inRange : .outOfRange
    }
}

/// Leitura de um stat pronta para a UI.
public struct StatReading: Hashable, Sendable, Identifiable {
    public let stat: Stat
    public let value: Double?
    public let sample: Int
    public let benchmark: Benchmark?

    public var id: String { stat.id }
    public var hasEnoughSample: Bool { sample >= stat.minimumSample }
    /// `nil` sem valor. Com amostra abaixo do mínimo o veredito existe, mas a UI deve atenuá-lo.
    public var verdict: Benchmark.Verdict? { value.flatMap { benchmark?.verdict(for: $0) } }
}

/// Resultado e stats de preflop de uma posição.
public struct PositionResult: Hashable, Sendable, Identifiable {
    public let position: Position
    public let hands: Int
    public let netBB: Double
    public let vpip: Double?
    public let pfr: Double?
    public let rfi: Double?
    public let threeBet: Double?

    public var id: Position { position }
    public var bbPer100: Double? { hands > 0 ? netBB / Double(hands) * 100 : nil }
}

/// Resultado num limite, para comparar os limites jogados lado a lado.
public struct StakeResult: Hashable, Sendable, Identifiable {
    public let stake: Stake
    public let hands: Int
    public let netUSD: Double
    public let netBB: Double
    public let evNetBB: Double
    /// Contra a tabela do próprio limite, só com amostra (`PlayerClassifier.redFlagMinimumSample`).
    public let redFlags: [Stat]

    public var id: Stake { stake }
    public var bbPer100: Double? { hands > 0 ? netBB / Double(hands) * 100 : nil }
    public var evBBPer100: Double? { hands > 0 ? evNetBB / Double(hands) * 100 : nil }

    public init(stake: Stake, counts: StatCounts) {
        self.stake = stake
        hands = counts["hands"]
        netUSD = counts.sum("net_usd")
        netBB = counts.sum("net_bb")
        evNetBB = counts.sum("ev_net_bb")
        redFlags = PlayerClassifier.redFlags(in: counts, reference: BenchmarkSet(tier: stake.tier))
    }
}

/// Tudo que o dashboard mostra, derivado de um `StatCounts` agregado. Puro e testável.
public struct DashboardSnapshot: Hashable, Sendable {
    public let hands: Int
    public let netUSD: Double
    public let netBB: Double
    public let rakeUSD: Double
    /// Resultado ajustado por all-in EV.
    public let evNetUSD: Double
    public let evNetBB: Double
    public let allInHands: Int
    public let readings: [StatReading]
    /// Na ordem UTG → BB; posições sem mãos ficam de fora.
    public let positions: [PositionResult]
    /// Primeira decisão pré-flop por spot, contra os ranges de referência.
    public let preflopSpots: [PreflopSpotCounts]
    /// De onde vieram as faixas de `readings`: limites jogados e tabelas.
    public let reference: BenchmarkSet
    /// Um por limite jogado, do menor para o maior. Vazio quando o recorte não informa os limites.
    public let stakeResults: [StakeResult]
    /// Mãos com 7 jogadores ou mais: as faixas de referência são só de 6-max.
    public let fullRingHands: Int

    public var bbPer100: Double? { hands > 0 ? netBB / Double(hands) * 100 : nil }
    public var evBBPer100: Double? { hands > 0 ? evNetBB / Double(hands) * 100 : nil }
    /// Gap VPIP − PFR em pontos percentuais (red flag acima de 6).
    public var vpipPfrGap: Double? {
        guard let vpip = reading(Stat.vpip)?.value, let pfr = reading(Stat.pfr)?.value else { return nil }
        return (vpip - pfr) * 100
    }

    public static let empty = DashboardSnapshot(counts: .empty)

    /// Recorte com os limites separados: a referência é a mistura das faixas jogadas.
    public init(countsByStake: [Stake: StatCounts], stats: [Stat] = Stat.v0) {
        self.init(counts: countsByStake.values.merged(), stats: stats, reference: BenchmarkSet(countsByStake: countsByStake),
                  stakeResults: countsByStake.map { StakeResult(stake: $0.key, counts: $0.value) }
                      .filter { $0.hands > 0 }.sorted { $0.stake < $1.stake })
    }

    public init(counts: StatCounts, stats: [Stat] = Stat.v0, reference: BenchmarkSet = .standard) {
        self.init(counts: counts, stats: stats, reference: reference, stakeResults: [])
    }

    private init(counts: StatCounts, stats: [Stat], reference: BenchmarkSet, stakeResults: [StakeResult]) {
        self.reference = reference
        self.stakeResults = stakeResults
        fullRingHands = (7...10).reduce(0) { $0 + counts["hands_tablesize|\($1)"] }
        hands = counts["hands"]
        netUSD = counts.sum("net_usd")
        netBB = counts.sum("net_bb")
        rakeUSD = counts.sum("rake_paid_usd")
        evNetUSD = counts.sum("ev_net_usd")
        evNetBB = counts.sum("ev_net_bb")
        allInHands = counts["allin_hands"]
        readings = stats.map {
            StatReading(stat: $0, value: $0.value(in: counts), sample: $0.sampleSize(in: counts), benchmark: reference[$0])
        }
        preflopSpots = PreflopSpotCounts.from(counts)
        positions = Position.allCases.compactMap { position in
            let key = position.rawValue
            let hands = counts["hands_pos|\(key)"]
            guard hands > 0 else { return nil }
            return PositionResult(
                position: position,
                hands: hands,
                netBB: counts.sum("net_bb_pos|\(key)"),
                vpip: counts.ratio("vpip|\(key)", "hands_pos|\(key)"),
                pfr: counts.ratio("pfr|\(key)", "hands_pos|\(key)"),
                rfi: counts.ratio("rfi|\(key)", "rfi_opp|\(key)"),
                threeBet: counts.ratio("3bet|\(key)", "3bet_opp|\(key)")
            )
        }
    }

    public func reading(_ stat: Stat) -> StatReading? { readings.first { $0.id == stat.id } }
}

/// Pontos das curvas de resultado real e ajustado por EV, acumuladas por mão.
public struct ResultCurve: Hashable, Sendable {
    public struct Point: Hashable, Sendable, Identifiable {
        public let hand: Int
        public let netBB: Double
        public let evNetBB: Double
        public var id: Int { hand }
    }

    public let points: [Point]

    /// - Parameters:
    ///   - perHand: (net bb, EV net bb) de cada mão em ordem cronológica.
    ///   - maxPoints: reduz a curva para no máximo esse número de pontos (mantém o último).
    public init(perHand: [(net: Double, ev: Double)], maxPoints: Int = 600) {
        guard !perHand.isEmpty else { points = []; return }
        let step = max(1, Int((Double(perHand.count) / Double(maxPoints)).rounded(.up)))
        var result: [Point] = [Point(hand: 0, netBB: 0, evNetBB: 0)]
        var net = 0.0, ev = 0.0
        for (index, value) in perHand.enumerated() {
            net += value.net
            ev += value.ev
            if (index + 1) % step == 0 || index == perHand.count - 1 {
                result.append(Point(hand: index + 1, netBB: net, evNetBB: ev))
            }
        }
        points = result
    }
}
