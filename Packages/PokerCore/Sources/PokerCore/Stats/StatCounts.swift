/// Contadores brutos somáveis. Um stat é sempre soma do numerador / soma do denominador:
/// nunca se faz média de porcentagens. As chaves seguem o `poker_summary_counts.json`,
/// com sufixo `|POS` para recortes por posição (ex.: `vpip|BTN`).
public struct StatCounts: Hashable, Sendable, Codable {
    public private(set) var counts: [String: Int]
    /// Medidas fracionárias: `net_bb`, `net_usd`, `rake_paid_usd` etc.
    public private(set) var sums: [String: Double]

    public init(counts: [String: Int] = [:], sums: [String: Double] = [:]) {
        self.counts = counts
        self.sums = sums
    }

    public static let empty = StatCounts()

    public subscript(_ key: String) -> Int { counts[key] ?? 0 }

    public func sum(_ key: String) -> Double { sums[key] ?? 0 }

    public mutating func increment(_ key: String, by value: Int = 1) {
        guard value != 0 else { return }
        counts[key, default: 0] += value
    }

    /// Incrementa a chave geral e a recortada por posição.
    public mutating func increment(_ key: String, position: Position?) {
        increment(key)
        if let position { increment("\(key)|\(position.rawValue)") }
    }

    public mutating func add(_ key: String, _ value: Double) {
        sums[key, default: 0] += value
    }

    public mutating func merge(_ other: StatCounts) {
        for (key, value) in other.counts { counts[key, default: 0] += value }
        for (key, value) in other.sums { sums[key, default: 0] += value }
    }

    public static func + (lhs: StatCounts, rhs: StatCounts) -> StatCounts {
        var result = lhs
        result.merge(rhs)
        return result
    }

    /// Numerador / denominador, ou `nil` sem oportunidades.
    public func ratio(_ numerator: String, _ denominator: String) -> Double? {
        let base = self[denominator]
        guard base > 0 else { return nil }
        return Double(self[numerator]) / Double(base)
    }
}

extension Sequence where Element == StatCounts {
    public func merged() -> StatCounts { reduce(into: .empty) { $0.merge($1) } }
}
