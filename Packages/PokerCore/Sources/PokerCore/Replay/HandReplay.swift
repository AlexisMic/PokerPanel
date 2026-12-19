/// Reconstrói a mão passo a passo para o replayer: stacks, apostas na street, pote e board.
public struct HandReplay: Sendable {
    public struct PlayerState: Hashable, Sendable, Identifiable {
        public let name: String
        public let seat: Int
        public let position: Position?
        public var stack: Cents
        /// Fichas na frente do jogador na street atual.
        public var committed: Cents
        public var folded: Bool
        public var cards: [Card]
        public var isActor: Bool
        public var id: String { name }
        public var isHero: Bool { name == ParsedHand.heroName }
    }

    public struct Step: Hashable, Sendable, Identifiable {
        public let index: Int
        public let street: Street
        public let title: String
        /// Board visível; em run-it-twice, todos os boards no passo final.
        public let boards: [[Card]]
        /// Pote total incluindo o que está na frente dos jogadores.
        public let pot: Cents
        public let players: [PlayerState]
        public var id: Int { index }
    }

    public let handID: String
    public let bigBlind: Cents
    public let steps: [Step]

    public init(hand: ParsedHand) {
        handID = hand.handID
        bigBlind = hand.bigBlind
        var players = hand.seats.filter(\.isDealtIn).sorted { $0.seat < $1.seat }.map {
            PlayerState(name: $0.player, seat: $0.seat, position: $0.position, stack: $0.startingStack,
                        committed: .zero, folded: false, cards: [], isActor: false)
        }
        func index(_ name: String) -> Int? { players.firstIndex { $0.name == name } }
        var collectedPot = Cents.zero
        var steps: [Step] = []
        let board = hand.boards.first ?? []

        func snapshot(_ street: Street, _ title: String, actor: String?, boards: [[Card]]? = nil) {
            var state = players
            for i in state.indices { state[i].isActor = state[i].name == actor }
            let pot = collectedPot + state.map(\.committed).sum()
            let visible = boards ?? [Array(board.prefix([0, 3, 4, 5][street.rawValue]))]
            steps.append(Step(index: steps.count, street: street, title: title, boards: visible, pot: pot, players: state))
        }

        func put(_ name: String, _ amount: Cents, dead: Bool = false) {
            guard let i = index(name), amount.value > 0 else { return }
            players[i].stack = players[i].stack - amount
            if dead { collectedPot = collectedPot + amount } else { players[i].committed = players[i].committed + amount }
        }

        func endStreet() {
            collectedPot = collectedPot + players.map(\.committed).sum()
            for i in players.indices { players[i].committed = .zero }
        }

        // Cartas: Hero sempre; vilões no showdown.
        if let hero = index(ParsedHand.heroName) { players[hero].cards = hand.heroCards }

        // Posts.
        for post in hand.posts {
            switch post.kind {
            case .missedBlind: put(post.player, post.amount, dead: true)
            case .straddle:
                let already = index(post.player).map { players[$0].committed } ?? .zero
                put(post.player, post.amount - already)
            case .smallBlind, .bigBlind: put(post.player, post.amount)
            }
        }
        snapshot(.preflop, "Blinds", actor: nil)

        for streetActions in hand.streets.sorted(by: { $0.street < $1.street }) {
            if streetActions.street > .preflop {
                endStreet()
                let cards = Array(board.prefix([0, 3, 4, 5][streetActions.street.rawValue]))
                snapshot(streetActions.street, Self.streetTitle(streetActions.street, cards), actor: nil)
            }
            for action in streetActions.actions {
                guard let i = index(action.player) else { continue }
                switch action.kind {
                case .fold: players[i].folded = true
                case .check: break
                case .call, .bet: put(action.player, action.amount)
                case .raise: put(action.player, (action.toAmount ?? action.amount) - players[i].committed)
                }
                snapshot(streetActions.street, Self.describe(action, bigBlind: hand.bigBlind), actor: action.player)
            }
        }

        // Uncalled bet volta antes do showdown.
        for (name, amount) in hand.uncalledReturned {
            guard let i = index(name) else { continue }
            if players[i].committed >= amount {
                players[i].committed = players[i].committed - amount
            } else {
                collectedPot = collectedPot - amount
            }
            players[i].stack = players[i].stack + amount
        }
        endStreet()

        // Board que saiu sem ação (all-in) e cartas mostradas.
        for (name, cards) in hand.shownCards { if let i = index(name) { players[i].cards = cards } }
        let lastStreet = steps.last?.street ?? .preflop
        let fullBoards = hand.boards.isEmpty ? [board] : hand.boards
        if hand.shownCards.count >= 2 || board.count > [0, 3, 4, 5][lastStreet.rawValue] {
            snapshot(.river, hand.runCount > 1 ? "Showdown (\(hand.runCount) boards)" : "Showdown", actor: nil, boards: fullBoards)
        }

        // Pagamento.
        let winners = hand.collected.filter { $0.value.value > 0 }
        for (name, amount) in winners {
            if let i = index(name) { players[i].stack = players[i].stack + amount }
        }
        collectedPot = .zero
        let summary = winners.sorted { $0.value > $1.value }.map { "\($0.key) leva \($0.value)" }.joined(separator: ", ")
        let fees = hand.pot.totalFees
        snapshot(lastStreet == .preflop && fullBoards.first?.isEmpty != false ? .preflop : .river,
                 summary + (fees.value > 0 ? " · taxas \(fees)" : ""), actor: nil, boards: fullBoards.filter { !$0.isEmpty }.isEmpty ? [[]] : fullBoards)
        self.steps = steps
    }

    static func streetTitle(_ street: Street, _ cards: [Card]) -> String {
        let name = switch street {
        case .preflop: "Pré-flop"
        case .flop: "Flop"
        case .turn: "Turn"
        case .river: "River"
        }
        return "\(name) " + cards.map(\.description).joined(separator: " ")
    }

    static func describe(_ action: Action, bigBlind: Cents) -> String {
        let allIn = action.isAllIn ? " (all-in)" : ""
        switch action.kind {
        case .fold: return "\(action.player) folda"
        case .check: return "\(action.player) passa"
        case .call: return "\(action.player) paga \(action.amount)\(allIn)"
        case .bet: return "\(action.player) aposta \(action.amount)\(allIn)"
        case .raise: return "\(action.player) aumenta para \(action.toAmount ?? action.amount)\(allIn)"
        }
    }
}
