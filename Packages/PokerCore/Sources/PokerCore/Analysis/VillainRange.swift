/// Estimativa do range de um oponente a partir da linha que ele jogou. É uma aproximação para dar contexto
/// à equity no replayer, não uma leitura de solver.
///
/// Pré-flop: range de referência pela posição e ação (open, call, 3bet, 4bet, limp, BB que deu check).
/// Pós-flop: cada aposta ou raise mantém só a parte mais forte; cada call tira a parte mais fraca.
public enum VillainRange {
    /// Linha pré-flop de um jogador, a partir da última ação voluntária dele.
    public enum PreflopLine: String, Hashable, Sendable {
        case open, call, threeBet, coldCallThreeBet, fourBet, limp, checkedBigBlind, unknown
    }

    /// Fração mantida em cada ação pós-flop.
    static let keepAfterBet = 0.55
    static let keepAfterRaise = 0.3
    static let keepAfterAllIn = 0.25
    static let dropAfterCall = 0.3

    static let defaultThreeBet = try! HandRange("TT+, AQs+, AKo, A5s, A4s, KQs")
    static let fourBet = try! HandRange("QQ+, AKs, AKo")
    static let callThreeBet = try! HandRange("88-QQ, AJs-AKs, KQs, AKo, QJs, JTs")
    static let defaultCall = try! HandRange("22-JJ, A2s-AQs, KTs+, QTs+, JTs, T9s, 98s, 87s, AJo, AQo, KQo")
    static let limp = try! HandRange("22+, A2s+, K2s+, Q5s+, J7s+, T7s+, 97s+, 86s+, 75s+, 65s, 54s, A2o+, K8o+, QTo+, JTo, T9o")
    static let anyHand = HandRange(HoleCardClass.all)
    static let bigBlindCheck = anyHand.subtracting(try! HandRange("QQ+, AKs, AKo"))

    /// Linha pré-flop de `player` (considerando só as primeiras `limit` ações do pré-flop) e o range correspondente.
    public static func preflop(_ player: String, in hand: ParsedHand, before limit: Int = .max) -> (PreflopLine, HandRange) {
        var raises = 0
        var openerPosition: Position?
        var line: PreflopLine = .unknown
        let position = hand.position(of: player)
        for action in hand.actions(on: .preflop).prefix(limit) {
            if action.player == player {
                switch action.kind {
                case .raise:
                    line = raises == 0 ? .open : raises == 1 ? .threeBet : .fourBet
                case .call:
                    line = raises == 0 ? .limp : raises == 1 ? .call : .coldCallThreeBet
                case .check:
                    if line == .unknown { line = .checkedBigBlind }
                case .fold, .bet:
                    break
                }
            }
            if action.kind == .raise {
                raises += 1
                if raises == 1 { openerPosition = hand.position(of: action.player) }
            }
        }

        let range: HandRange
        switch line {
        case .open:
            range = position.flatMap(PreflopRanges.rfi)?.all ?? defaultCall.union(defaultThreeBet)
        case .call:
            if let position, let openerPosition, let ranges = PreflopRanges.vsOpen(hero: position, opener: openerPosition),
               ranges.call.all.combos > 0 {
                range = ranges.call.all
            } else {
                range = defaultCall
            }
        case .threeBet:
            if let position, let openerPosition, let ranges = PreflopRanges.vsOpen(hero: position, opener: openerPosition) {
                range = ranges.threeBet.all
            } else {
                range = defaultThreeBet
            }
        case .coldCallThreeBet: range = callThreeBet
        case .fourBet: range = fourBet
        case .limp: range = limp
        case .checkedBigBlind: range = bigBlindCheck
        case .unknown: range = anyHand
        }
        return (line, range)
    }

    /// Range de `player` no momento de uma decisão do Hero: `street` e as ações anteriores a `actionIndex` nela.
    public static func estimate(_ player: String, in hand: ParsedHand, street: Street, before actionIndex: Int) -> ComboRange {
        let (_, preflopRange) = preflop(player, in: hand, before: street == .preflop ? actionIndex : .max)
        let board = hand.boards.first ?? []
        var range = ComboRange(preflopRange).removing(hand.heroCards)
        for streetActions in hand.streets.sorted(by: { $0.street < $1.street }) where streetActions.street > .preflop {
            guard streetActions.street <= street else { break }
            let visible = Array(board.prefix([0, 3, 4, 5][streetActions.street.rawValue]))
            guard visible.count >= 3 else { break }
            let actions = streetActions.street == street ? Array(streetActions.actions.prefix(actionIndex)) : streetActions.actions
            for action in actions where action.player == player {
                switch action.kind {
                case .bet, .raise:
                    let keep = action.isAllIn ? keepAfterAllIn : action.kind == .raise ? keepAfterRaise : keepAfterBet
                    range = range.keepingTop(keep, board: visible)
                case .call:
                    range = range.droppingBottom(action.isAllIn ? 0.5 : dropAfterCall, board: visible)
                case .check, .fold:
                    break
                }
            }
        }
        return range
    }
}
