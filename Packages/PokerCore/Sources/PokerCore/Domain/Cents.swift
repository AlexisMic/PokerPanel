/// Valor monetário exato em centavos. Nada de `Double` para dinheiro.
public struct Cents: Hashable, Comparable, Sendable, Codable, AdditiveArithmetic, CustomStringConvertible {
    public var value: Int64

    public init(_ value: Int64) { self.value = value }

    public static let zero = Cents(0)

    /// Aceita `$13.17`, `13.17`, `$10`, `$0.1`, `$1,234.5`. Mais de 2 casas decimais retorna `nil`.
    public init?<S: StringProtocol>(parsing text: S) {
        var integer: Int64 = 0
        var fraction: Int64 = 0
        var fractionDigits = 0
        var seenDot = false
        var seenDigit = false
        for byte in text.utf8 {
            switch byte {
            case UInt8(ascii: "$"), UInt8(ascii: ","):
                continue
            case UInt8(ascii: "."):
                if seenDot { return nil }
                seenDot = true
            case UInt8(ascii: "0")...UInt8(ascii: "9"):
                seenDigit = true
                let digit = Int64(byte - UInt8(ascii: "0"))
                if seenDot {
                    fractionDigits += 1
                    if fractionDigits > 2 { return nil }
                    fraction = fraction * 10 + digit
                } else {
                    integer = integer * 10 + digit
                }
            default:
                return nil
            }
        }
        guard seenDigit else { return nil }
        if fractionDigits == 1 { fraction *= 10 }
        self.value = integer * 100 + fraction
    }

    public static func + (lhs: Cents, rhs: Cents) -> Cents { Cents(lhs.value + rhs.value) }
    public static func - (lhs: Cents, rhs: Cents) -> Cents { Cents(lhs.value - rhs.value) }
    public static prefix func - (x: Cents) -> Cents { Cents(-x.value) }
    public static func < (lhs: Cents, rhs: Cents) -> Bool { lhs.value < rhs.value }

    public var description: String {
        let sign = value < 0 ? "-" : ""
        let absolute = value.magnitude
        let fraction = absolute % 100
        return "\(sign)$\(absolute / 100).\(fraction < 10 ? "0" : "")\(fraction)"
    }
}

extension Sequence where Element == Cents {
    public func sum() -> Cents { reduce(.zero, +) }
}
