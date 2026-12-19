public struct Card: Hashable, Sendable, Codable, CustomStringConvertible {
    public enum Rank: Int, Sendable, Codable, CaseIterable, Comparable {
        case two = 2, three, four, five, six, seven, eight, nine, ten, jack, queen, king, ace
        public static func < (lhs: Rank, rhs: Rank) -> Bool { lhs.rawValue < rhs.rawValue }

        init?(symbol: Character) {
            switch symbol {
            case "2": self = .two
            case "3": self = .three
            case "4": self = .four
            case "5": self = .five
            case "6": self = .six
            case "7": self = .seven
            case "8": self = .eight
            case "9": self = .nine
            case "T": self = .ten
            case "J": self = .jack
            case "Q": self = .queen
            case "K": self = .king
            case "A": self = .ace
            default: return nil
            }
        }

        public var symbol: Character { Array("23456789TJQKA")[rawValue - 2] }
    }

    public enum Suit: Character, Sendable, Codable, CaseIterable {
        case clubs = "c", diamonds = "d", hearts = "h", spades = "s"
    }

    public let rank: Rank
    public let suit: Suit

    public init(rank: Rank, suit: Suit) {
        self.rank = rank
        self.suit = suit
    }

    /// `"Ah"`, `"Td"`.
    public init?<S: StringProtocol>(_ text: S) {
        guard text.count == 2,
              let rank = Rank(symbol: text[text.startIndex]),
              let suit = Suit(rawValue: text[text.index(after: text.startIndex)])
        else { return nil }
        self.init(rank: rank, suit: suit)
    }

    public var description: String { "\(rank.symbol)\(suit.rawValue)" }
}

extension Card {
    /// Lê todas as cartas de um trecho como `[Kh 3s 6h] [4c]`.
    static func cards<S: StringProtocol>(inBrackets text: S) -> [Card]? {
        var result: [Card] = []
        var pending: [UInt8] = []
        func flush() -> Bool {
            defer { pending.removeAll(keepingCapacity: true) }
            if pending.isEmpty { return true }
            guard pending.count == 2,
                  let rank = Rank(symbol: Character(Unicode.Scalar(pending[0]))),
                  let suit = Suit(rawValue: Character(Unicode.Scalar(pending[1])))
            else { return false }
            result.append(Card(rank: rank, suit: suit))
            return true
        }
        for byte in text.utf8 {
            if byte == UInt8(ascii: "[") || byte == UInt8(ascii: "]") || byte == UInt8(ascii: " ") {
                guard flush() else { return nil }
            } else {
                pending.append(byte)
            }
        }
        guard flush() else { return nil }
        return result
    }
}
