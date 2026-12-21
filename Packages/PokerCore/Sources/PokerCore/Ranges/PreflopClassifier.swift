/// Primeira decisão pré-flop do Hero comparada com os ranges de referência.
public struct PreflopCheck: Codable, Hashable, Sendable {
    public enum Spot: String, Codable, Sendable {
        /// Pote não aberto.
        case rfi
        /// Contra um open, sem callers nem limpers.
        case vsOpen = "vs_open"
    }

    public enum Action: String, Codable, Sendable {
        case raise, call, fold, limp
    }

    public enum Expected: String, Codable, Sendable {
        case raise, threeBet = "3bet", call, fold
        /// Mão limítrofe: qualquer ação razoável vale.
        case mixed
    }

    public enum Verdict: String, Codable, Sendable, CaseIterable {
        case inRange = "in_range"
        /// Mão mista: nunca conta como desvio.
        case borderline
        /// Jogou uma mão fora do range.
        case tooLoose = "too_loose"
        /// Foldou uma mão do núcleo do range.
        case tooTight = "too_tight"
        /// Ação que o range não usa nesse spot (limp, flat do SB fora do que é aceito).
        case wrongAction = "wrong_action"

        public var isDeviation: Bool { self == .tooLoose || self == .tooTight || self == .wrongAction }
    }

    public let spot: Spot
    public let position: Position
    /// Quem abriu, em `vs_open`.
    public let opener: Position?
    /// Classe da mão: "AKo", "76s", "QQ".
    public let hand: String
    public let action: Action
    public let expected: Expected
    public let verdict: Verdict

    /// Chave do spot para resumos: "RFI BTN", "BB vs CO".
    public var spotKey: String {
        switch spot {
        case .rfi: "RFI \(position.rawValue)"
        case .vsOpen: "\(position.rawValue) vs \(opener?.rawValue ?? "?")"
        }
    }
}

public enum PreflopClassifier {
    /// Faixa de stack do Hero (em bb) em que os ranges de 100bb valem. No RFI o range quase não muda até 200bb
    /// (e quem joga fundo tem os maiores potes nessa faixa); contra open, o limite fica em 150bb.
    static let stackRange = 60.0...200.0
    static let vsOpenStackRange = 60.0...150.0
    /// Opens maiores que isso (em bb) ficam fora: os ranges supõem 2-3bb.
    static let maxOpenBB = 4.0

    /// `nil` quando o spot não é coberto na v1: potes com limp, squeeze, enfrentar 3bet, straddle ou missed
    /// blind, stack fora de 60-200bb no RFI ou de 60-150bb contra open, open acima de 4bb, menos de 3 jogadores, ou sem as cartas do Hero.
    public static func check(_ hand: ParsedHand, hero: String = ParsedHand.heroName) -> PreflopCheck? {
        guard let seat = hand.seats.first(where: { $0.player == hero && $0.isDealtIn }),
              let position = seat.position, hand.tableSize >= 3,
              let holeClass = HoleCardClass(cards: hand.heroCards),
              !hand.posts.contains(where: { $0.kind == .straddle || $0.kind == .missedBlind }),
              hand.bigBlind.value > 0
        else { return nil }
        let bb = Double(hand.bigBlind.value)
        let stackBB = Double(seat.startingStack.value) / bb
        guard stackRange.contains(stackBB) else { return nil }

        var raises = 0, limpers = 0, callers = 0
        var opener: String?
        var openTo = 0.0
        for action in hand.actions(on: .preflop) {
            if action.player == hero {
                if raises > 0, !vsOpenStackRange.contains(stackBB) { return nil }
                return classify(action, position: position, holeClass: holeClass, raises: raises, limpers: limpers,
                                callers: callers, opener: opener.flatMap(hand.position(of:)), openToBB: openTo / bb)
            }
            switch action.kind {
            case .raise:
                raises += 1
                callers = 0
                if raises == 1 {
                    opener = action.player
                    openTo = Double((action.toAmount ?? action.amount).value)
                }
            case .call:
                if raises == 0 { limpers += 1 } else { callers += 1 }
            default:
                break
            }
        }
        return nil
    }

    private static func classify(_ action: Action, position: Position, holeClass: HoleCardClass, raises: Int,
                                 limpers: Int, callers: Int, opener: Position?, openToBB: Double) -> PreflopCheck? {
        let hand = holeClass.description
        switch (raises, limpers, callers) {
        case (0, 0, _):
            guard let range = PreflopRanges.rfi(position) else { return nil }
            let taken: PreflopCheck.Action
            switch action.kind {
            case .raise: taken = .raise
            case .call: taken = .limp
            case .fold: taken = .fold
            default: return nil
            }
            let inCore = range.core.contains(holeClass), inBorder = range.borderline.contains(holeClass)
            let expected: PreflopCheck.Expected = inCore ? .raise : inBorder ? .mixed : .fold
            let verdict: PreflopCheck.Verdict
            switch taken {
            case .raise: verdict = inCore ? .inRange : inBorder ? .borderline : .tooLoose
            case .limp: verdict = .wrongAction
            default: verdict = inCore ? .tooTight : inBorder ? .borderline : .inRange
            }
            return PreflopCheck(spot: .rfi, position: position, opener: nil, hand: hand, action: taken,
                                expected: expected, verdict: verdict)

        case (1, 0, 0):
            guard let opener, openToBB <= maxOpenBB,
                  let ranges = PreflopRanges.vsOpen(hero: position, opener: opener) else { return nil }
            let taken: PreflopCheck.Action
            switch action.kind {
            case .raise: taken = .raise
            case .call: taken = .call
            case .fold: taken = .fold
            default: return nil
            }
            let (threeBet, call) = ranges
            let expected: PreflopCheck.Expected =
                threeBet.core.contains(holeClass) ? .threeBet
                : call.core.contains(holeClass) ? .call
                : threeBet.all.union(call.all).contains(holeClass) ? .mixed : .fold
            let verdict: PreflopCheck.Verdict
            switch taken {
            case .raise:
                verdict = threeBet.core.contains(holeClass) ? .inRange
                    : threeBet.borderline.contains(holeClass) || call.all.contains(holeClass) ? .borderline
                    : .tooLoose
            case .call:
                if call.core.contains(holeClass) {
                    verdict = .inRange
                } else if call.borderline.contains(holeClass) {
                    verdict = .borderline
                } else if threeBet.all.contains(holeClass) {
                    // Flat com mão de 3bet: aceitável em posição; no SB o range é 3bet ou fold.
                    verdict = position == .sb ? .wrongAction : .borderline
                } else {
                    verdict = position == .sb && opener != .btn ? .wrongAction : .tooLoose
                }
            default:
                verdict = threeBet.core.contains(holeClass) || call.core.contains(holeClass) ? .tooTight
                    : threeBet.borderline.contains(holeClass) || call.borderline.contains(holeClass) ? .borderline
                    : .inRange
            }
            return PreflopCheck(spot: .vsOpen, position: position, opener: opener, hand: hand, action: taken,
                                expected: expected, verdict: verdict)

        default:
            return nil
        }
    }
}

/// Contagem de um spot pré-flop num período, a partir dos contadores `pf_*` do HandFacts (versão 3).
public struct PreflopSpotCounts: Hashable, Sendable {
    public let spot: String
    public let hands: Int
    public let verdicts: [PreflopCheck.Verdict: Int]

    public var deviations: Int { verdicts.filter { $0.key.isDeviation }.values.reduce(0, +) }

    /// Spots com pelo menos uma mão, mais frequentes primeiro.
    public static func from(_ counts: StatCounts) -> [PreflopSpotCounts] {
        counts.counts.keys.filter { $0.hasPrefix("pf_spot|") }.map { key in
            let spot = String(key.dropFirst("pf_spot|".count))
            var verdicts: [PreflopCheck.Verdict: Int] = [:]
            for verdict in PreflopCheck.Verdict.allCases {
                let n = counts["pf_\(verdict.rawValue)|\(spot)"]
                if n > 0 { verdicts[verdict] = n }
            }
            return PreflopSpotCounts(spot: spot, hands: counts[key], verdicts: verdicts)
        }
        .filter { $0.hands > 0 }
        .sorted { ($0.hands, $1.spot) > ($1.hands, $0.spot) }
    }

    /// Spot com desvio numa mão só (contadores de uma mão), para escolher exemplos.
    public static func deviationSpot(in handCounts: StatCounts) -> String? {
        for verdict in PreflopCheck.Verdict.allCases where verdict.isDeviation {
            let prefix = "pf_\(verdict.rawValue)|"
            if let key = handCounts.counts.keys.first(where: { $0.hasPrefix(prefix) && handCounts[$0] > 0 }) {
                return String(key.dropFirst(prefix.count))
            }
        }
        return nil
    }
}
