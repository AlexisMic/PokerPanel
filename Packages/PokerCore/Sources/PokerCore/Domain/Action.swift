public enum Street: Int, Sendable, Codable, CaseIterable, Comparable {
    case preflop, flop, turn, river
    public static func < (lhs: Street, rhs: Street) -> Bool { lhs.rawValue < rhs.rawValue }
}

public struct Action: Hashable, Sendable, Codable {
    public enum Kind: String, Sendable, Codable {
        case fold, check, call, bet, raise
    }

    public let player: String
    public let kind: Kind
    /// call/bet: fichas adicionadas. raise: o incremento sobre a aposta atual, como no arquivo (`raises $0.2 to $0.3`).
    public let amount: Cents
    /// Só em raise: total do jogador na street depois do raise.
    public let toAmount: Cents?
    public let isAllIn: Bool

    public init(player: String, kind: Kind, amount: Cents = .zero, toAmount: Cents? = nil, isAllIn: Bool = false) {
        self.player = player
        self.kind = kind
        self.amount = amount
        self.toAmount = toAmount
        self.isAllIn = isAllIn
    }

    public var isVoluntary: Bool { kind == .call || kind == .bet || kind == .raise }
    public var isAggressive: Bool { kind == .bet || kind == .raise }
}

public struct Post: Hashable, Sendable, Codable {
    public enum Kind: String, Sendable, Codable {
        /// Blinds normais: contam para completar o call.
        case smallBlind, bigBlind
        /// `posts missed blind`: dinheiro morto, não conta para o call.
        case missedBlind
        /// `X: straddle $0.2`: aposta viva; o valor é o total do jogador no pré-flop.
        case straddle
    }

    public let player: String
    public let kind: Kind
    public let amount: Cents

    public init(player: String, kind: Kind, amount: Cents) {
        self.player = player
        self.kind = kind
        self.amount = amount
    }

    public var isDead: Bool { kind == .missedBlind }
}

public struct StreetActions: Hashable, Sendable, Codable {
    public let street: Street
    public internal(set) var actions: [Action]
}
