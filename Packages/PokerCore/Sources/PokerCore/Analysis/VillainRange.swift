/// Range de um jogador ao fim do pré-flop, pela posição e pela ação dele. Mão mista entra com a frequência dela.
///
/// O pós-flop não é decidido aqui: heads-up quem refina o range é o solver (`PostflopRead`); com três ou mais
/// jogadores, o `PostflopModel`.
public enum VillainRange {
    /// Linha pré-flop de um jogador, a partir da última ação voluntária dele.
    public enum PreflopLine: String, Hashable, Sendable {
        case open, call, threeBet, coldCallThreeBet, fourBet, callFourBet, limp, checkedBigBlind, unknown
    }

    static let defaultThreeBet = PreflopRange(core: "TT+, AQs+, AKo", borderline: "A5s, A4s, KQs, AJs, AQo")
    static let fourBet = PreflopRange(core: "QQ+, AKs, AKo", borderline: "JJ, A5s, A4s")
    static let fiveBet = PreflopRange(core: "KK+", borderline: "QQ, AKs, AKo")
    static let callFourBet = PreflopRange(core: "TT-KK, AQs, AKs, AKo", borderline: "99, AJs, KQs")
    /// Quem abriu de UTG/HJ e pagou o 3bet.
    static let callThreeBetEarly = PreflopRange(core: "88-QQ, AJs-AKs, KQs, AKo", borderline: "77, 66, ATs, KJs, QJs, JTs, T9s, AQo")
    /// Quem abriu de CO/BTN/SB (range mais largo) e pagou o 3bet.
    static let callThreeBetLate = PreflopRange(core: "66-JJ, ATs-AQs, KTs+, QTs+, JTs, T9s, AQo",
                                               borderline: "QQ, AKs, AKo, 55-22, A9s-A2s, K9s, Q9s, J9s, 98s, 87s, 76s, 65s, AJo, KQo")
    static let defaultCall = PreflopRange(core: "22-JJ, ATs-AQs, KTs+, QTs+, JTs, T9s, 98s, AQo",
                                          borderline: "A2s-A9s, 87s, 76s, AJo, KQo")
    static let limp = PreflopRange(core: "22+, A2s+, K2s+, Q5s+, J7s+, T7s+, 97s+, 86s+, 75s+, 65s, 54s, A2o+, K8o+, QTo+, JTo, T9o")
    static let bigBlindCheck = HandRange(HoleCardClass.all).subtracting(try! HandRange("QQ+, AKs, AKo"))

    /// Range de referência para continuar contra um 3bet (pagar ou 4bet) de quem abriu de `position`, ou contra 4bet.
    static func continuing(raises: Int, position: Position?) -> (call: PreflopRange, raise: PreflopRange)? {
        switch raises {
        case 2: ([.co, .btn, .sb].contains(position) ? callThreeBetLate : callThreeBetEarly, fourBet)
        case 3: (callFourBet, fiveBet)
        default: nil
        }
    }

    /// Linha pré-flop de `player` (considerando só as primeiras `limit` ações do pré-flop) e o range correspondente.
    /// `style` alarga ou estreita o range de cada ação; quem só viu o flop de graça no BB ou não agiu tem qualquer mão, com qualquer perfil.
    public static func preflop(_ player: String, in hand: ParsedHand, before limit: Int = .max,
                               style: VillainStyle = .gto) -> (line: PreflopLine, range: ComboRange) {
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
                    line = raises == 0 ? .limp : raises == 1 ? .call : raises == 2 ? .coldCallThreeBet : .callFourBet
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

        let vsOpen: (threeBet: PreflopRange, call: PreflopRange)? = if let position, let openerPosition {
            PreflopRanges.vsOpen(hero: position, opener: openerPosition)
        } else {
            nil
        }
        let range: ComboRange = switch line {
        case .open:
            ComboRange(position.flatMap(PreflopRanges.rfi) ?? defaultCall)
        case .call:
            // SB quase não paga no range de referência; quem pagou mesmo assim tem o range de call genérico.
            ComboRange((position == .sb ? nil : vsOpen?.call) ?? defaultCall)
        case .threeBet:
            ComboRange(vsOpen?.threeBet ?? defaultThreeBet)
        case .coldCallThreeBet:
            ComboRange([.co, .btn, .sb].contains(openerPosition) ? callThreeBetLate : callThreeBetEarly)
        case .fourBet: ComboRange(fourBet)
        case .callFourBet: ComboRange(callFourBet)
        case .limp: ComboRange(limp)
        case .checkedBigBlind: ComboRange(bigBlindCheck)
        case .unknown: ComboRange(HandRange(HoleCardClass.all))
        }
        guard style != .gto, line != .checkedBigBlind, line != .unknown else { return (line, range) }
        let widths = style.preflop
        let scaled: ComboRange = switch line {
        case .open: range.scaled(by: widths.open)
        case .limp: range.scaled(by: widths.limp)
        case .threeBet: range.scaled(by: widths.threeBet)
        case .fourBet: range.scaled(by: widths.reraise)
        case .call:
            range.scaled(by: widths.call, raising: (ComboRange(vsOpen?.threeBet ?? defaultThreeBet), widths.threeBet))
        case .coldCallThreeBet: range.scaled(by: widths.call, raising: (ComboRange(fourBet), widths.reraise))
        case .callFourBet: range.scaled(by: widths.call, raising: (ComboRange(fiveBet), widths.reraise))
        case .checkedBigBlind, .unknown: range
        }
        return (line, scaled)
    }
}

extension ComboRange {
    /// Cada mão com a frequência dela no range.
    init(_ range: PreflopRange) {
        self.init(range.all.classes.filter { range.weight(of: $0) > 0 }.flatMap { hand in
            Combo.combos(of: hand).map { Combo($0.first, $0.second, weight: range.weight(of: hand)) }
        })
    }
}
