import Foundation
import PokerCore
import SwiftUI

enum Format {
    static func percent(_ value: Double?) -> String {
        value.map { $0.formatted(.percent.precision(.fractionLength(1))) } ?? "—"
    }

    static func decimal(_ value: Double?, digits: Int = 1) -> String {
        value.map { $0.formatted(.number.precision(.fractionLength(digits))) } ?? "—"
    }

    static func signed(_ value: Double?, digits: Int = 1) -> String {
        value.map { $0.formatted(.number.precision(.fractionLength(digits)).sign(strategy: .always(includingZero: false))) } ?? "—"
    }

    static func usd(_ value: Double) -> String {
        value.formatted(.currency(code: "USD").sign(strategy: .always(showZero: false)))
    }

    static func integer(_ value: Int) -> String { value.formatted(.number) }

    /// Valor em dólar no locale do app, sem sinal (replayer e imagens de compartilhar).
    static func money(_ cents: Cents) -> String {
        (Double(cents.value) / 100).formatted(.currency(code: "USD"))
    }

    static func reading(_ reading: StatReading) -> String {
        switch reading.stat.kind {
        case .percentage: percent(reading.value)
        case .ratio: decimal(reading.value, digits: 2)
        case .per100: signed(reading.value, digits: 2)
        }
    }

    static func target(_ reading: StatReading) -> String? {
        guard let target = reading.benchmark?.target else { return nil }
        switch reading.stat.kind {
        case .percentage: return String(localized: "\(percent(target.lowerBound)) to \(percent(target.upperBound))", comment: "Benchmark range, e.g. 21% to 27%")
        case .ratio, .per100: return String(localized: "\(decimal(target.lowerBound)) to \(decimal(target.upperBound))", comment: "Benchmark range, e.g. 21% to 27%")
        }
    }
}

extension Color {
    static func result(_ value: Double) -> Color {
        value > 0 ? .green : value < 0 ? .red : .secondary
    }

    static func verdict(_ verdict: Benchmark.Verdict?) -> Color {
        switch verdict {
        case .inRange: .green
        case .outOfRange: .orange
        case .redFlag: .red
        case nil: .secondary
        }
    }
}
