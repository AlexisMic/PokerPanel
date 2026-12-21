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
        reading.benchmark.map { range($0.target, kind: reading.stat.kind) }
    }

    /// Faixa de benchmark no formato da stat ("21% a 27%", "2,5 a 3,5").
    static func range(_ range: ClosedRange<Double>, kind: Stat.Kind) -> String {
        String(localized: "\(threshold(range.lowerBound, kind: kind)) to \(threshold(range.upperBound, kind: kind))",
               comment: "Benchmark range, e.g. 21% to 27%")
    }

    /// Um limite de benchmark sem sinal (porcentagem ou número com uma casa).
    static func threshold(_ value: Double, kind: Stat.Kind) -> String {
        switch kind {
        case .percentage: percent(value)
        case .ratio, .per100: decimal(value)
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
