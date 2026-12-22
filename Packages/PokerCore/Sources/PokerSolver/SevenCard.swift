/// Avaliador de 7 cartas sem alocação, para o solver. Carta = `(rank - 2) * 4 + naipe` (0...51).
/// O valor é comparável só entre si: maior = mão melhor. Coberto por teste contra o `HandEvaluator`.
public enum SevenCard {
    public static func evaluate(_ cards: UInt64) -> UInt32 {
        var c: UInt32 = 0, d: UInt32 = 0, h: UInt32 = 0, s: UInt32 = 0
        var rest = cards
        while rest != 0 {
            let code = UInt32(truncatingIfNeeded: rest.trailingZeroBitCount)
            rest &= rest &- 1
            let bit = UInt32(1) << (code >> 2)
            switch code & 3 {
            case 0: c |= bit
            case 1: d |= bit
            case 2: h |= bit
            default: s |= bit
            }
        }
        var flush: UInt32 = 0
        if c.nonzeroBitCount >= 5 { flush = c }
        if d.nonzeroBitCount >= 5 { flush = d }
        if h.nonzeroBitCount >= 5 { flush = h }
        if s.nonzeroBitCount >= 5 { flush = s }
        if flush != 0 {
            let high = straightHigh(flush)
            return high != 0 ? 8 << 26 | high : 5 << 26 | top(flush, 5)
        }

        let any = c | d | h | s
        let quads = c & d & h & s
        let atLeast3 = (c & d & h) | (c & d & s) | (c & h & s) | (d & h & s)
        let atLeast2 = (c & d) | (c & h) | (c & s) | (d & h) | (d & s) | (h & s)
        if quads != 0 { return 7 << 26 | top(quads, 1) << 13 | top(any & ~quads, 1) }
        if atLeast3 != 0 {
            let trips = top(atLeast3, 1)
            let pair = atLeast2 & ~trips
            if pair != 0 { return 6 << 26 | trips << 13 | top(pair, 1) }
        }
        let high = straightHigh(any)
        if high != 0 { return 4 << 26 | high }
        if atLeast3 != 0 { return 3 << 26 | atLeast3 << 13 | top(any & ~atLeast3, 2) }
        if atLeast2 != 0 {
            let pairs = top(atLeast2, 2)
            return pairs.nonzeroBitCount == 2
                ? 2 << 26 | pairs << 13 | top(any & ~pairs, 1)
                : 1 << 26 | pairs << 13 | top(any & ~pairs, 3)
        }
        return top(any, 5)
    }

    /// Mantém só os `count` bits mais altos.
    private static func top(_ mask: UInt32, _ count: Int) -> UInt32 {
        var m = mask
        while m.nonzeroBitCount > count { m &= m &- 1 }
        return m
    }

    /// Bit da carta alta da sequência (0 = não há). Na roda, a carta alta é o cinco.
    private static func straightHigh(_ mask: UInt32) -> UInt32 {
        let shifted = mask << 1 | mask >> 12 & 1
        let run = shifted & shifted << 1 & shifted << 2 & shifted << 3 & shifted << 4
        return run == 0 ? 0 : top(run, 1)
    }
}
