/// Conjunto de classes de mão. Guardado como bitmask de 169 posições (3 × UInt64).
public struct HandRange: Hashable, Sendable, CustomStringConvertible {
    private var bits: (UInt64, UInt64, UInt64) = (0, 0, 0)

    public init() {}

    public init<S: Sequence>(_ classes: S) where S.Element == HoleCardClass {
        for c in classes { insert(c) }
    }

    /// Range na notação usual: `"66+, A2s+, KTs+, AJo+, 77-JJ, AQs-ATs, KQ"`.
    public init(_ notation: String) throws {
        self.init(try RangeNotation.parse(notation))
    }

    public mutating func insert(_ c: HoleCardClass) {
        let i = c.index
        switch i / 64 {
        case 0: bits.0 |= 1 << UInt64(i % 64)
        case 1: bits.1 |= 1 << UInt64(i % 64)
        default: bits.2 |= 1 << UInt64(i % 64)
        }
    }

    public func contains(_ c: HoleCardClass) -> Bool {
        let i = c.index
        let word = i / 64 == 0 ? bits.0 : i / 64 == 1 ? bits.1 : bits.2
        return word & (1 << UInt64(i % 64)) != 0
    }

    public func union(_ other: HandRange) -> HandRange {
        var r = self
        r.bits = (bits.0 | other.bits.0, bits.1 | other.bits.1, bits.2 | other.bits.2)
        return r
    }

    public func subtracting(_ other: HandRange) -> HandRange {
        var r = self
        r.bits = (bits.0 & ~other.bits.0, bits.1 & ~other.bits.1, bits.2 & ~other.bits.2)
        return r
    }

    public var classes: [HoleCardClass] { HoleCardClass.all.filter(contains) }
    public var combos: Int { classes.reduce(0) { $0 + $1.combos } }
    /// Porcentagem das 1.326 combinações.
    public var percent: Double { Double(combos) / 13.26 }

    public var description: String { classes.map(\.description).joined(separator: ", ") }

    public static func == (lhs: HandRange, rhs: HandRange) -> Bool {
        lhs.bits.0 == rhs.bits.0 && lhs.bits.1 == rhs.bits.1 && lhs.bits.2 == rhs.bits.2
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(bits.0)
        hasher.combine(bits.1)
        hasher.combine(bits.2)
    }
}

/// Parser da notação de ranges. Itens separados por vírgula:
/// - par: `"77"`, `"66+"` (66 até AA), `"77-JJ"`;
/// - não par: `"AKs"`, `"AJo+"` (AJo até AKo), `"KTs+"` (KTs, KJs, KQs), `"A5s-A2s"`;
/// - sem sufixo vale suited e offsuit: `"KQ"`, `"KJ+"`.
public enum RangeNotation {
    public struct ParseError: Error, Hashable, CustomStringConvertible {
        public let item: String
        public var description: String { "item de range inválido: \(item)" }
    }

    public static func parse(_ notation: String) throws -> [HoleCardClass] {
        var result: [HoleCardClass] = []
        for raw in notation.split(separator: ",") {
            let item = raw.trimmingCharacters(in: .whitespaces)
            guard !item.isEmpty else { continue }
            guard let classes = parseItem(item) else { throw ParseError(item: item) }
            result += classes
        }
        return result
    }

    private static func parseItem(_ item: String) -> [HoleCardClass]? {
        if let dash = item.firstIndex(of: "-") {
            return span(String(item[..<dash]), String(item[item.index(after: dash)...]))
        }
        let plus = item.hasSuffix("+")
        let body = Array(plus ? item.dropLast() : Substring(item))
        guard body.count == 2 || body.count == 3,
              let a = Card.Rank(symbol: body[0]), let b = Card.Rank(symbol: body[1]) else { return nil }
        let kinds = suitedness(body)
        guard let kinds else { return nil }
        if a == b {
            guard body.count == 2 else { return nil }
            let ranks = plus ? Card.Rank.allCases.filter { $0 >= a } : [a]
            return ranks.map { HoleCardClass(high: $0, low: $0, suited: false) }
        }
        let high = max(a, b), low = min(a, b)
        let lows = plus ? Card.Rank.allCases.filter { $0 >= low && $0 < high } : [low]
        return lows.flatMap { l in kinds.map { HoleCardClass(high: high, low: l, suited: $0) } }
    }

    /// `"77-JJ"` ou `"AQs-ATs"` (mesma carta alta, kicker variando).
    private static func span(_ from: String, _ to: String) -> [HoleCardClass]? {
        let f = Array(from), t = Array(to)
        guard f.count == t.count, f.count == 2 || f.count == 3,
              let f0 = Card.Rank(symbol: f[0]), let f1 = Card.Rank(symbol: f[1]),
              let t0 = Card.Rank(symbol: t[0]), let t1 = Card.Rank(symbol: t[1]) else { return nil }
        if f0 == f1 {
            guard t0 == t1, f.count == 2 else { return nil }
            return Card.Rank.allCases.filter { $0 >= min(f0, t0) && $0 <= max(f0, t0) }
                .map { HoleCardClass(high: $0, low: $0, suited: false) }
        }
        guard f0 == t0, let kinds = suitedness(f), suitedness(t) == kinds else { return nil }
        let lows = Card.Rank.allCases.filter { $0 >= min(f1, t1) && $0 <= max(f1, t1) && $0 < f0 }
        return lows.flatMap { l in kinds.map { HoleCardClass(high: f0, low: l, suited: $0) } }
    }

    private static func suitedness(_ body: [Character]) -> [Bool]? {
        guard body.count == 3 else { return [true, false] }
        switch body[2] {
        case "s": return [true]
        case "o": return [false]
        default: return nil
        }
    }
}
