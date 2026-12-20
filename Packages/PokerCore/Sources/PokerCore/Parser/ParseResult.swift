public struct ParseWarning: Hashable, Sendable, Codable, CustomStringConvertible {
    public enum Kind: Hashable, Sendable, Codable {
        /// Linha que não casa com nenhum padrão conhecido.
        case unknownLine(String)
        /// Soma das contribuições - uncalled != Total pot.
        case potMismatch(contributed: Cents, totalPot: Cents)
        /// Total pot - taxas != soma dos `collected`.
        case collectedMismatch(expected: Cents, collected: Cents)
        case missingHero
        case invalidValue(String)
    }

    public let kind: Kind
    /// Linha dentro da mão, começando em 1. `nil` para avisos da mão inteira.
    public let line: Int?

    /// Texto técnico em inglês (ggtool e logs). A UI traduz a partir de `kind`.
    public var description: String {
        let prefix = line.map { "line \($0): " } ?? ""
        switch kind {
        case .unknownLine(let text): return prefix + "unknown line: \(text)"
        case .potMismatch(let c, let t): return prefix + "contributions \(c) != Total pot \(t)"
        case .collectedMismatch(let e, let c): return prefix + "net pot \(e) != collected \(c)"
        case .missingHero: return prefix + "Hero was not dealt in"
        case .invalidValue(let text): return prefix + "invalid value: \(text)"
        }
    }
}

public struct RejectedHand: Hashable, Sendable, Codable, Error {
    public enum Reason: Hashable, Sendable, Codable {
        case tournament
        case unsupportedGame(String)
        case malformedHeader
    }

    public let handID: String?
    public let reason: Reason
    public let header: String
}

public enum ParseResult: Hashable, Sendable {
    case hand(ParsedHand)
    case rejected(RejectedHand)

    public var hand: ParsedHand? {
        if case .hand(let hand) = self { return hand }
        return nil
    }

    public var rejected: RejectedHand? {
        if case .rejected(let rejected) = self { return rejected }
        return nil
    }
}

public struct ParseOutput: Sendable {
    /// Mãos aceitas, ordenadas por data e hand ID (o arquivo vem da mais nova para a mais antiga).
    public let hands: [ParsedHand]
    public let rejected: [RejectedHand]

    public var handsWithWarnings: [ParsedHand] { hands.filter { !$0.warnings.isEmpty } }
}
