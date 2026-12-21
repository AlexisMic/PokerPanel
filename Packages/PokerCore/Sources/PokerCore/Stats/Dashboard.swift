/// Faixa de referência para NL10 6-max (arquivo de benchmarks do projeto).
/// Porcentagens em fração (0.21 = 21%); AF e bb/100 em valor bruto.
public struct Benchmark: Hashable, Sendable {
    public enum Verdict: Hashable, Sendable {
        case inRange, outOfRange, redFlag
    }

    /// Faixa "Winning NL10".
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

extension Benchmark {
    /// Chave = `Stat.id`.
    public static let nl10: [String: Benchmark] = [
        Stat.vpip.id: Benchmark(0.21...0.27, redBelow: 0.18, redAbove: 0.30),
        Stat.pfr.id: Benchmark(0.17...0.23),
        Stat.threeBet.id: Benchmark(0.06...0.10, redBelow: 0.04, redAbove: 0.12),
        Stat.foldToThreeBet.id: Benchmark(0.52...0.65, redBelow: 0.45, redAbove: 0.70),
        Stat.fourBet.id: Benchmark(0.02...0.035, redBelow: 0.01, redAbove: 0.05),
        Stat.steal.id: Benchmark(0.35...0.45, redBelow: 0.28),
        Stat.bbFoldVsSteal.id: Benchmark(0.45...0.55, redAbove: 0.65),
        Stat.cbetFlop.id: Benchmark(0.55...0.70, redBelow: 0.45, redAbove: 0.80),
        Stat.cbetTurn.id: Benchmark(0.40...0.55, redBelow: 0.30),
        Stat.cbetRiver.id: Benchmark(0.30...0.45, redBelow: 0.22),
        Stat.foldToCbetFlop.id: Benchmark(0.40...0.55, redAbove: 0.60),
        Stat.wtsd.id: Benchmark(0.26...0.30, redBelow: 0.23, redAbove: 0.33),
        Stat.wsd.id: Benchmark(0.50...0.55, redBelow: 0.46),
        Stat.aggressionFactor.id: Benchmark(2.5...3.5, redBelow: 1.8),
        Stat.bbPer100.id: Benchmark(3...8),
    ]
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

    public var bbPer100: Double? { hands > 0 ? netBB / Double(hands) * 100 : nil }
    public var evBBPer100: Double? { hands > 0 ? evNetBB / Double(hands) * 100 : nil }
    /// Gap VPIP − PFR em pontos percentuais (red flag acima de 6).
    public var vpipPfrGap: Double? {
        guard let vpip = reading(Stat.vpip)?.value, let pfr = reading(Stat.pfr)?.value else { return nil }
        return (vpip - pfr) * 100
    }

    public static let empty = DashboardSnapshot(counts: .empty)

    public init(counts: StatCounts, stats: [Stat] = Stat.v0, benchmarks: [String: Benchmark] = Benchmark.nl10) {
        hands = counts["hands"]
        netUSD = counts.sum("net_usd")
        netBB = counts.sum("net_bb")
        rakeUSD = counts.sum("rake_paid_usd")
        evNetUSD = counts.sum("ev_net_usd")
        evNetBB = counts.sum("ev_net_bb")
        allInHands = counts["allin_hands"]
        readings = stats.map {
            StatReading(stat: $0, value: $0.value(in: counts), sample: $0.sampleSize(in: counts), benchmark: benchmarks[$0.id])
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
