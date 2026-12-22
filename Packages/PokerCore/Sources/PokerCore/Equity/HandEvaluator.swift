/// Avaliador de 5 a 7 cartas por bitmask, sem alocação. Maior valor = mão melhor.
///
/// Formato do valor: categoria nos bits 20+ e até 5 ranks de desempate (4 bits cada) abaixo.
public enum HandEvaluator {
    public enum Category: Int, Sendable, Comparable, CaseIterable {
        case highCard, pair, twoPair, trips, straight, flush, fullHouse, quads, straightFlush
        public static func < (lhs: Category, rhs: Category) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    /// Carta compacta: `(rank - 2) * 4 + naipe`, 0...51.
    public typealias Code = UInt8

    @inlinable
    public static func code(_ card: Card) -> Code {
        Code((card.rank.rawValue - 2) * 4) + suitIndex(card.suit)
    }

    /// Inverso de `code`.
    public static func card(_ code: Code) -> Card {
        Card(rank: Card.Rank(rawValue: Int(code >> 2) + 2)!, suit: [.clubs, .diamonds, .hearts, .spades][Int(code & 3)])
    }

    @usableFromInline
    static func suitIndex(_ suit: Card.Suit) -> Code {
        switch suit {
        case .clubs: 0
        case .diamonds: 1
        case .hearts: 2
        case .spades: 3
        }
    }

    public static func category(of value: UInt32) -> Category {
        Category(rawValue: Int(value >> 20)) ?? .highCard
    }

    public static func evaluate(_ cards: [Card]) -> UInt32 {
        precondition((5...7).contains(cards.count), "avaliador aceita 5 a 7 cartas")
        var suits: (UInt16, UInt16, UInt16, UInt16) = (0, 0, 0, 0)
        for card in cards { add(code(card), to: &suits) }
        return evaluate(suits: suits)
    }

    /// Adiciona uma carta às máscaras por naipe.
    @inlinable
    public static func add(_ code: Code, to suits: inout (UInt16, UInt16, UInt16, UInt16)) {
        let bit = UInt16(1) << UInt16(code >> 2)
        switch code & 3 {
        case 0: suits.0 |= bit
        case 1: suits.1 |= bit
        case 2: suits.2 |= bit
        default: suits.3 |= bit
        }
    }

    /// Avalia a partir das máscaras de rank por naipe (bit 0 = dois, bit 12 = ás).
    public static func evaluate(suits: (UInt16, UInt16, UInt16, UInt16)) -> UInt32 {
        let (c, d, h, s) = suits
        for mask in [c, d, h, s] where mask.nonzeroBitCount >= 5 {
            if let high = straightHigh(mask) { return pack(.straightFlush, [high]) }
            return pack(.flush, topRanks(mask, 5))
        }

        // Contagem por rank via máscaras: quem aparece 1, 2, 3, 4 vezes.
        let any = c | d | h | s
        let quads = c & d & h & s
        let atLeast3 = (c & d & h) | (c & d & s) | (c & h & s) | (d & h & s)
        let atLeast2 = (c & d) | (c & h) | (c & s) | (d & h) | (d & s) | (h & s)
        let trips = atLeast3 & ~quads
        let pairs = atLeast2 & ~atLeast3

        if quads != 0 {
            let q = highestRank(quads)
            return pack(.quads, [q] + topRanks(any & ~(1 << q), 1))
        }
        if trips != 0 {
            let t = highestRank(trips)
            let rest = (trips & ~(1 << t)) | pairs
            if rest != 0 { return pack(.fullHouse, [t, highestRank(rest)]) }
        }
        if let high = straightHigh(any) { return pack(.straight, [high]) }
        if trips != 0 {
            let t = highestRank(trips)
            return pack(.trips, [t] + topRanks(any & ~(1 << t), 2))
        }
        if pairs.nonzeroBitCount >= 2 {
            let top = topRanks(pairs, 2)
            let kickers = any & ~(1 << top[0]) & ~(1 << top[1])
            return pack(.twoPair, top + topRanks(kickers, 1))
        }
        if pairs != 0 {
            let p = highestRank(pairs)
            return pack(.pair, [p] + topRanks(any & ~(1 << p), 3))
        }
        return pack(.highCard, topRanks(any, 5))
    }

    // MARK: Auxiliares

    private static func highestRank(_ mask: UInt16) -> UInt16 {
        UInt16(15 - mask.leadingZeroBitCount)
    }

    private static func topRanks(_ mask: UInt16, _ count: Int) -> [UInt16] {
        var result: [UInt16] = []
        result.reserveCapacity(count)
        var m = mask
        while result.count < count, m != 0 {
            let r = highestRank(m)
            result.append(r)
            m &= ~(1 << r)
        }
        return result
    }

    /// Rank da carta mais alta do straight (bit index), considerando a roda A-5.
    private static func straightHigh(_ mask: UInt16) -> UInt16? {
        let wheel: UInt16 = 0b1_0000_0000_1111 // A 5 4 3 2
        var high: UInt16 = 12
        while high >= 4 {
            let window: UInt16 = 0b11111 << (high - 4)
            if mask & window == window { return high }
            high -= 1
        }
        return mask & wheel == wheel ? 3 : nil
    }

    private static func pack(_ category: Category, _ ranks: [UInt16]) -> UInt32 {
        var value = UInt32(category.rawValue) << 20
        for (index, rank) in ranks.prefix(5).enumerated() {
            value |= UInt32(rank + 1) << UInt32(16 - index * 4)
        }
        return value
    }
}
