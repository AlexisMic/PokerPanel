/// Uma das 169 classes de mão inicial: par ("QQ"), suited ("AKs") ou offsuit ("AKo").
public struct HoleCardClass: Hashable, Sendable, Comparable, CustomStringConvertible {
    /// Carta mais alta (igual a `low` em pares).
    public let high: Card.Rank
    public let low: Card.Rank
    /// Sempre `false` em pares.
    public let suited: Bool

    public init(high: Card.Rank, low: Card.Rank, suited: Bool) {
        self.high = max(high, low)
        self.low = min(high, low)
        self.suited = high == low ? false : suited
    }

    /// Classe das duas cartas do Hero.
    public init?(cards: [Card]) {
        guard cards.count == 2, cards[0] != cards[1] else { return nil }
        self.init(high: cards[0].rank, low: cards[1].rank, suited: cards[0].suit == cards[1].suit)
    }

    /// `"AKs"`, `"AKo"`, `"QQ"`.
    public init?<S: StringProtocol>(_ text: S) {
        let chars = Array(text)
        guard chars.count == 2 || chars.count == 3,
              let a = Card.Rank(symbol: chars[0]), let b = Card.Rank(symbol: chars[1]) else { return nil }
        if a == b {
            guard chars.count == 2 else { return nil }
            self.init(high: a, low: b, suited: false)
        } else {
            guard chars.count == 3, chars[2] == "s" || chars[2] == "o" else { return nil }
            self.init(high: a, low: b, suited: chars[2] == "s")
        }
    }

    public var isPair: Bool { high == low }

    /// Combinações de cartas: 6 (par), 4 (suited) ou 12 (offsuit). Total das 169 classes: 1.326.
    public var combos: Int { isPair ? 6 : suited ? 4 : 12 }

    /// Índice 0-168 (pares 0-12, suited 13-90, offsuit 91-168), para guardar ranges em vetor.
    public var index: Int {
        let h = high.rawValue - 2, l = low.rawValue - 2
        if isPair { return h }
        let offset = h * (h - 1) / 2 + l
        return 13 + (suited ? 0 : 78) + offset
    }

    public var description: String {
        isPair ? "\(high.symbol)\(low.symbol)" : "\(high.symbol)\(low.symbol)\(suited ? "s" : "o")"
    }

    public static let all: [HoleCardClass] = {
        var result: [HoleCardClass] = []
        for high in Card.Rank.allCases {
            for low in Card.Rank.allCases where low <= high {
                if low == high {
                    result.append(HoleCardClass(high: high, low: low, suited: false))
                } else {
                    result.append(HoleCardClass(high: high, low: low, suited: true))
                    result.append(HoleCardClass(high: high, low: low, suited: false))
                }
            }
        }
        return result.sorted { $0.index < $1.index }
    }()

    public static func < (lhs: HoleCardClass, rhs: HoleCardClass) -> Bool { lhs.index < rhs.index }
}
