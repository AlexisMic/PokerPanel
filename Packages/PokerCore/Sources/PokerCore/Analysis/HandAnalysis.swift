/// Análise local de cada decisão do Hero numa mão, street por street. Sem rede e sem custo.
///
/// Pré-flop: a primeira decisão é julgada pelos ranges de referência (`PreflopClassifier`). Depois disso, e em
/// todas as streets pós-flop, o julgamento compara a equity do Hero contra um range estimado dos oponentes
/// (`VillainRange`) com as pot odds. É uma leitura automática para orientar a revisão, não saída de solver.
public struct HandAnalysis: Hashable, Sendable {
    public enum Verdict: String, Hashable, Sendable, CaseIterable, Comparable {
        case good, fine, questionable, mistake

        public static func < (lhs: Verdict, rhs: Verdict) -> Bool {
            allCases.firstIndex(of: lhs)! < allCases.firstIndex(of: rhs)!
        }
    }

    /// Por que a decisão recebeu o veredito. Sem texto: a UI monta a frase no idioma do app.
    public enum Reason: String, Hashable, Sendable {
        // Pré-flop, pelos ranges de referência.
        case inRange, borderline, tooLoose, tooTight, wrongAction
        // Enfrentando aposta.
        case callWithOdds, callCloseToOdds, callWithoutOdds
        case foldWithoutOdds, foldWithEquity, foldStrongHand
        case valueRaise, semiBluffRaise, bluffRaise
        // Sem aposta para pagar.
        case valueBet, semiBluffBet, bluffBet, thinBet
        case checkBehindStrong
    }

    /// Papel da ação na mão.
    public enum Role: String, Hashable, Sendable {
        /// `probeBet`: Hero age primeiro numa street depois de outra pessoa ter a iniciativa.
        /// `barrel`: segue apostando depois de ter apostado na street anterior.
        /// `stab`: aposta quando todos deram check antes dele, sem ter a iniciativa.
        case open, isoRaise, threeBet, fourBet, cbet, donkBet, checkRaise, probeBet, barrel, stab
    }

    public enum Note: Hashable, Sendable {
        /// Primeira decisão pré-flop comparada com o range de referência.
        case preflop(PreflopCheck)
        /// Spot pré-flop que os ranges não cobrem (limp, 3bet, straddle, stack fora da faixa...).
        case preflopNotCovered
        case strength(HandStrength)
        /// Equity mínima para pagar: a pagar / (pote + a pagar).
        case potOdds(needed: Double)
        /// Tamanho da aposta em fração do pote (raise: o aumento sobre o pote depois do call).
        case betSize(potFraction: Double)
        /// Equity contra o range estimado dos oponentes ativos.
        case equityVsRange(Double, opponents: Int)
        /// Equity contra as cartas que os oponentes mostraram depois (só para revisar, o Hero não sabia).
        case equityVsShown(Double)
        case role(Role)
    }

    public struct Decision: Hashable, Sendable, Identifiable {
        /// Ordem da ação do Hero na mão (0 = primeira).
        public let id: Int
        public let street: Street
        public let action: Action
        /// Pote antes da ação, incluindo as apostas na mesa.
        public let potBefore: Cents
        public let toCall: Cents
        public let notes: [Note]
        public let verdict: Verdict?
        public let reason: Reason?

        public var equityVsRange: Double? {
            notes.lazy.compactMap { if case let .equityVsRange(e, _) = $0 { e } else { nil } }.first
        }
    }

    /// Situação no começo de cada street que o Hero jogou.
    public struct StreetContext: Hashable, Sendable, Identifiable {
        public let street: Street
        public let board: [Card]
        public let pot: Cents
        /// Menor stack entre o Hero e o maior oponente ativo.
        public let effectiveStack: Cents
        public let opponents: Int
        public var id: Street { street }

        /// Stack-to-pot ratio; `nil` no pré-flop.
        public var spr: Double? {
            guard street > .preflop, pot.value > 0 else { return nil }
            return Double(effectiveStack.value) / Double(pot.value)
        }
    }

    public let handID: String
    public let bigBlind: Cents
    public let streets: [StreetContext]
    public let decisions: [Decision]

    /// Pior veredito da mão (para destacar na lista).
    public var worstVerdict: Verdict? { decisions.compactMap(\.verdict).max() }

    public func decisions(on street: Street) -> [Decision] { decisions.filter { $0.street == street } }

    // MARK: Limiares

    /// Margem de equity abaixo das pot odds ainda aceita num call (odds implícitas, draws).
    static func callMargin(_ street: Street) -> Double {
        switch street {
        case .preflop: 0.1
        case .flop: 0.12
        case .turn: 0.08
        case .river: 0.04
        }
    }

    /// Equity acima das pot odds a partir da qual o fold é questionável.
    static let foldMargin = 0.12
    static let valueThreshold = 0.6
    static let bluffThreshold = 0.35
    static let checkBehindThreshold = 0.75

    // MARK: Construção

    public init(hand: ParsedHand, hero: String = ParsedHand.heroName, samples: Int = 3_000) {
        handID = hand.handID
        bigBlind = hand.bigBlind
        let board = hand.boards.first ?? []
        let heroCards = hand.heroCards

        var stacks: [String: Cents] = [:]
        for seat in hand.seats where seat.isDealtIn { stacks[seat.player] = seat.startingStack }
        var committed: [String: Cents] = [:]
        var collected = Cents.zero
        var folded = Set<String>()

        func put(_ player: String, _ amount: Cents, dead: Bool = false) {
            guard amount.value > 0 else { return }
            stacks[player] = (stacks[player] ?? .zero) - amount
            if dead { collected = collected + amount } else { committed[player] = (committed[player] ?? .zero) + amount }
        }
        for post in hand.posts {
            switch post.kind {
            case .missedBlind: put(post.player, post.amount, dead: true)
            case .straddle: put(post.player, post.amount - (committed[post.player] ?? .zero))
            case .smallBlind, .bigBlind: put(post.player, post.amount)
            }
        }

        let preflopCheck = PreflopClassifier.check(hand, hero: hero)
        var preflopAggressor: String?
        var previousStreetAggressor: String?
        var currentStreetAggressor: String?
        var streetContexts: [StreetContext] = []
        var decisions: [Decision] = []

        for streetActions in hand.streets.sorted(by: { $0.street < $1.street }) {
            let street = streetActions.street
            if street > .preflop {
                previousStreetAggressor = currentStreetAggressor
                currentStreetAggressor = nil
                collected = collected + committed.values.sum()
                committed = [:]
            }
            let visible = Array(board.prefix([0, 3, 4, 5][street.rawValue]))
            let active = { stacks.keys.filter { !folded.contains($0) } }
            if !folded.contains(hero), stacks[hero] != nil {
                let opponents = active().filter { $0 != hero }
                let biggest = opponents.map { (stacks[$0] ?? .zero) + (committed[$0] ?? .zero) }.max() ?? .zero
                let heroTotal = (stacks[hero] ?? .zero) + (committed[hero] ?? .zero)
                streetContexts.append(StreetContext(street: street, board: visible,
                                                    pot: collected + committed.values.sum(),
                                                    effectiveStack: min(heroTotal, biggest), opponents: opponents.count))
            }

            var raisesThisStreet = 0
            var betThisStreet = false
            var heroChecked = false
            for (index, action) in streetActions.actions.enumerated() {
                let maxCommitted = committed.values.max() ?? .zero
                let mine = committed[action.player] ?? .zero
                if action.player == hero {
                    let pot = collected + committed.values.sum()
                    let toCall = min(maxCommitted - mine, (stacks[hero] ?? .zero))
                    let opponents = active().filter { $0 != hero }
                    let decision = Self.decide(
                        hand: hand, hero: hero, heroCards: heroCards, street: street, index: index, action: action,
                        visible: visible, pot: pot, toCall: toCall, maxCommitted: maxCommitted,
                        opponents: opponents, isFirstPreflop: street == .preflop && !decisions.contains { $0.street == .preflop },
                        preflopCheck: preflopCheck, raisesThisStreet: raisesThisStreet, betThisStreet: betThisStreet,
                        heroChecked: heroChecked, preflopAggressor: preflopAggressor,
                        previousStreetAggressor: street == .flop ? preflopAggressor : previousStreetAggressor,
                        closesAction: index == streetActions.actions.count - 1,
                        id: decisions.count, samples: samples)
                    decisions.append(decision)
                }

                switch action.kind {
                case .fold: folded.insert(action.player)
                case .check:
                    if action.player == hero { heroChecked = true }
                case .call, .bet: put(action.player, action.amount)
                case .raise: put(action.player, (action.toAmount ?? action.amount) - mine)
                }
                if action.isAggressive {
                    betThisStreet = true
                    if action.kind == .raise || street > .preflop { raisesThisStreet += 1 }
                    if street == .preflop { preflopAggressor = action.player }
                    currentStreetAggressor = action.player
                }
            }
        }
        self.streets = streetContexts
        self.decisions = decisions
    }

    private static func decide(
        hand: ParsedHand, hero: String, heroCards: [Card], street: Street, index: Int, action: Action,
        visible: [Card], pot: Cents, toCall: Cents, maxCommitted: Cents, opponents: [String], isFirstPreflop: Bool,
        preflopCheck: PreflopCheck?, raisesThisStreet: Int, betThisStreet: Bool, heroChecked: Bool,
        preflopAggressor: String?, previousStreetAggressor: String?, closesAction: Bool, id: Int, samples: Int
    ) -> Decision {
        var notes: [Note] = []
        var verdict: Verdict?
        var reason: Reason?

        // Papel da ação.
        if action.isAggressive {
            let role: Role? = switch street {
            case .preflop:
                raisesThisStreet == 0
                    ? (hand.actions(on: .preflop).prefix(index).contains { $0.kind == .call } ? .isoRaise : .open)
                    : raisesThisStreet == 1 ? .threeBet : .fourBet
            default:
                if heroChecked, action.kind == .raise {
                    .checkRaise
                } else if action.kind == .bet, !betThisStreet {
                    if preflopAggressor == hero, street == .flop {
                        .cbet
                    } else if let aggressor = preflopAggressor, aggressor != hero, opponents.contains(aggressor),
                              street == .flop, !hand.actions(on: .flop).prefix(index).contains(where: { $0.player == aggressor }) {
                        .donkBet
                    } else if street > .flop, previousStreetAggressor == hero {
                        .barrel
                    } else if hand.actions(on: street).prefix(index).contains(where: { $0.kind == .check }) {
                        .stab
                    } else if street > .flop {
                        .probeBet
                    } else {
                        nil
                    }
                } else {
                    nil
                }
            }
            if let role { notes.append(.role(role)) }
        }

        // Força da mão (pós-flop).
        let strength = HandStrength(hole: heroCards, board: visible)
        if let strength { notes.append(.strength(strength)) }

        // Pot odds e tamanho.
        // No pré-flop o preço só conta enfrentando raise (completar o big blind num open não é "pagar").
        let facingBet = toCall.value > 0 && (street > .preflop || raisesThisStreet > 0)
        let needed: Double? = facingBet ? Double(toCall.value) / Double((pot + toCall).value) : nil
        if let needed { notes.append(.potOdds(needed: needed)) }
        if street > .preflop, pot.value > 0 {
            switch action.kind {
            case .bet:
                notes.append(.betSize(potFraction: Double(action.amount.value) / Double(pot.value)))
            case .raise:
                let raiseBy = (action.toAmount ?? action.amount) - maxCommitted
                let base = pot + toCall
                if base.value > 0 { notes.append(.betSize(potFraction: Double(raiseBy.value) / Double(base.value))) }
            default:
                break
            }
        }

        // Pré-flop: primeira decisão pelos ranges.
        if street == .preflop, isFirstPreflop {
            if let preflopCheck {
                notes.insert(.preflop(preflopCheck), at: 0)
                (verdict, reason) = switch preflopCheck.verdict {
                case .inRange: (.good, .inRange)
                case .borderline: (.fine, .borderline)
                case .tooLoose: (.mistake, .tooLoose)
                case .tooTight: (.mistake, .tooTight)
                case .wrongAction: (.mistake, .wrongAction)
                }
            } else {
                notes.insert(.preflopNotCovered, at: 0)
            }
        }

        // Equity contra o range estimado: pós-flop sempre; pré-flop só enfrentando raise (oponentes que já entraram).
        guard heroCards.count == 2 else { return Decision(id: id, street: street, action: action, potBefore: pot, toCall: toCall, notes: notes, verdict: verdict, reason: reason) }
        let relevant: [String] = street == .preflop
            ? (toCall.value > 0 && raisesThisStreet > 0
                ? opponents.filter { player in hand.actions(on: .preflop).prefix(index).contains { $0.player == player && $0.isVoluntary } }
                : [])
            : opponents
        var equity: Double?
        if !relevant.isEmpty {
            let ranges = relevant.map { VillainRange.estimate($0, in: hand, street: street, before: index) }
            equity = RangeEquity.equity(hero: heroCards, board: visible, opponents: ranges, samples: samples,
                                        seed: 0xA11_E9 &+ UInt64(id))
            if let equity { notes.append(.equityVsRange(equity, opponents: relevant.count)) }

            let shown = relevant.compactMap { hand.shownCards[$0] }
            if shown.count == relevant.count, shown.allSatisfy({ $0.count == 2 }) {
                let all = [heroCards] + shown
                if Set(all.flatMap { $0 } + visible).count == all.count * 2 + visible.count {
                    let shares = EquityCalculator(samples: 5_000).equities(hands: all, board: visible)
                    notes.append(.equityVsShown(shares[0]))
                }
            }
        }

        // A primeira decisão pré-flop coberta pelos ranges já tem veredito.
        guard verdict == nil, !(street == .preflop && isFirstPreflop && preflopCheck != nil), let equity else {
            return Decision(id: id, street: street, action: action, potBefore: pot, toCall: toCall, notes: notes, verdict: verdict, reason: reason)
        }

        if let needed {
            switch action.kind {
            case .fold:
                if let strength, strength.made.isStrong, !action.isAllIn, equity >= needed {
                    (verdict, reason) = (.questionable, .foldStrongHand)
                } else if equity >= needed + foldMargin {
                    (verdict, reason) = (.questionable, .foldWithEquity)
                } else {
                    (verdict, reason) = (.fine, .foldWithoutOdds)
                }
            case .call:
                if equity >= needed {
                    (verdict, reason) = (.good, .callWithOdds)
                } else if equity + callMargin(street) >= needed {
                    (verdict, reason) = (.fine, .callCloseToOdds)
                } else {
                    (verdict, reason) = (street == .river ? .mistake : .questionable, .callWithoutOdds)
                }
            case .raise:
                if equity >= valueThreshold {
                    (verdict, reason) = (.good, .valueRaise)
                } else if strength?.hasStrongDraw == true {
                    (verdict, reason) = (.fine, .semiBluffRaise)
                } else {
                    reason = .bluffRaise
                }
            case .check, .bet:
                break
            }
        } else {
            switch action.kind {
            case .bet, .raise:
                if equity >= valueThreshold {
                    (verdict, reason) = (.good, .valueBet)
                } else if strength?.hasStrongDraw == true {
                    (verdict, reason) = (.fine, .semiBluffBet)
                } else if equity < bluffThreshold {
                    reason = .bluffBet
                } else if street == .river, equity < 0.5 {
                    // No river, aposta fina sem estar à frente do range que paga.
                    (verdict, reason) = (.questionable, .thinBet)
                } else {
                    (verdict, reason) = (.fine, .thinBet)
                }
            case .check:
                if street == .river, closesAction, opponents.count == 1, equity >= checkBehindThreshold {
                    (verdict, reason) = (.questionable, .checkBehindStrong)
                }
            case .fold, .call:
                break
            }
        }
        return Decision(id: id, street: street, action: action, potBefore: pot, toCall: toCall, notes: notes, verdict: verdict, reason: reason)
    }
}
