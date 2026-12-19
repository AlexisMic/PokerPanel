/// Stats da v0 com numerador e denominador explícitos (ver plano da v0).
public struct Stat: Hashable, Sendable, Identifiable {
    public enum Kind: Hashable, Sendable {
        /// Porcentagem: numerador / denominador.
        case percentage
        /// Razão simples (AF).
        case ratio
        /// bb por 100 mãos: soma de `numerator` (medida) / mãos * 100.
        case per100
    }

    public let id: String
    public let name: String
    public let numerator: String
    public let denominator: String
    public let kind: Kind
    /// Mínimo de amostra do arquivo de benchmarks, medido no denominador.
    public let minimumSample: Int

    public init(id: String, name: String, numerator: String, denominator: String, kind: Kind = .percentage, minimumSample: Int) {
        self.id = id
        self.name = name
        self.numerator = numerator
        self.denominator = denominator
        self.kind = kind
        self.minimumSample = minimumSample
    }

    public func value(in counts: StatCounts, position: Position? = nil) -> Double? {
        let suffix = position.map { "|\($0.rawValue)" } ?? ""
        switch kind {
        case .percentage, .ratio:
            return counts.ratio(numerator + suffix, denominator + suffix)
        case .per100:
            let hands = counts[denominator + suffix]
            guard hands > 0 else { return nil }
            return counts.sum(numerator + suffix) / Double(hands) * 100
        }
    }

    public func sampleSize(in counts: StatCounts, position: Position? = nil) -> Int {
        counts[denominator + (position.map { "|\($0.rawValue)" } ?? "")]
    }

    public func hasEnoughSample(in counts: StatCounts, position: Position? = nil) -> Bool {
        sampleSize(in: counts, position: position) >= minimumSample
    }
}

extension Stat {
    public static let vpip = Stat(id: "vpip", name: "VPIP", numerator: "vpip", denominator: "hands", minimumSample: 3_000)
    public static let pfr = Stat(id: "pfr", name: "PFR", numerator: "pfr", denominator: "hands", minimumSample: 3_000)
    public static let rfi = Stat(id: "rfi", name: "RFI", numerator: "rfi", denominator: "rfi_opp", minimumSample: 3_000)
    public static let threeBet = Stat(id: "3bet", name: "3bet", numerator: "3bet", denominator: "3bet_opp", minimumSample: 10_000)
    public static let foldToThreeBet = Stat(id: "fold_to_3bet", name: "Fold to 3bet", numerator: "vs_3bet_fold", denominator: "vs_3bet_opp", minimumSample: 10_000)
    public static let fourBet = Stat(id: "4bet", name: "4bet", numerator: "4bet", denominator: "4bet_opp", minimumSample: 10_000)
    public static let steal = Stat(id: "steal", name: "Steal", numerator: "steal", denominator: "steal_opp", minimumSample: 10_000)
    public static let bbFoldVsSteal = Stat(id: "bb_fold_vs_steal", name: "BB fold vs steal", numerator: "bb_vs_steal_fold", denominator: "bb_vs_steal_opp", minimumSample: 10_000)
    public static let cbetFlop = Stat(id: "cbet_flop", name: "C-bet flop", numerator: "cbet_flop", denominator: "cbet_flop_opp", minimumSample: 10_000)
    public static let cbetTurn = Stat(id: "cbet_turn", name: "C-bet turn", numerator: "cbet_turn", denominator: "cbet_turn_opp", minimumSample: 10_000)
    public static let cbetRiver = Stat(id: "cbet_river", name: "C-bet river", numerator: "cbet_river", denominator: "cbet_river_opp", minimumSample: 10_000)
    public static let foldToCbetFlop = Stat(id: "fold_to_cbet_flop", name: "Fold to c-bet flop", numerator: "f2cb_fold", denominator: "f2cb_opp", minimumSample: 10_000)
    public static let wtsd = Stat(id: "wtsd", name: "WTSD", numerator: "wtsd", denominator: "saw_flop", minimumSample: 10_000)
    public static let wsd = Stat(id: "wsd", name: "W$SD", numerator: "wsd", denominator: "wtsd", minimumSample: 10_000)
    public static let aggressionFactor = Stat(id: "af", name: "AF", numerator: "af_betraise", denominator: "af_call", kind: .ratio, minimumSample: 10_000)
    public static let bbPer100 = Stat(id: "bb100", name: "bb/100", numerator: "net_bb", denominator: "hands", kind: .per100, minimumSample: 50_000)

    /// Ordem do dashboard.
    public static let v0: [Stat] = [
        .vpip, .pfr, .threeBet, .foldToThreeBet, .fourBet, .steal, .bbFoldVsSteal,
        .cbetFlop, .cbetTurn, .cbetRiver, .foldToCbetFlop, .wtsd, .wsd, .aggressionFactor, .bbPer100,
    ]
}
