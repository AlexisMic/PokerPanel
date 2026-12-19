import Foundation

/// Filtro de período do dashboard. As datas das mãos já estão no fuso escolhido no parser.
public enum ReportPeriod: Hashable, Sendable, Identifiable {
    case all
    case today
    case last7Days
    case last30Days
    case thisMonth
    case thisYear
    case month(year: Int, month: Int)

    public var id: String {
        switch self {
        case .all: "all"
        case .today: "today"
        case .last7Days: "7d"
        case .last30Days: "30d"
        case .thisMonth: "month"
        case .thisYear: "year"
        case let .month(year, month): String(format: "%04d-%02d", year, month)
        }
    }

    /// Intervalo fechado `[start, end]`.
    public func range(now: Date = .now, calendar: Calendar = .current) -> ClosedRange<Date> {
        switch self {
        case .all:
            return Date.distantPast...Date.distantFuture
        case .today:
            return Self.interval(of: .day, containing: now, calendar: calendar)
        case .last7Days:
            return calendar.date(byAdding: .day, value: -7, to: now)!...now
        case .last30Days:
            return calendar.date(byAdding: .day, value: -30, to: now)!...now
        case .thisMonth:
            return Self.interval(of: .month, containing: now, calendar: calendar)
        case .thisYear:
            return Self.interval(of: .year, containing: now, calendar: calendar)
        case let .month(year, month):
            let start = calendar.date(from: DateComponents(year: year, month: month, day: 1))!
            return Self.interval(of: .month, containing: start, calendar: calendar)
        }
    }

    private static func interval(of component: Calendar.Component, containing date: Date, calendar: Calendar) -> ClosedRange<Date> {
        let interval = calendar.dateInterval(of: component, for: date)!
        return interval.start...interval.end.addingTimeInterval(-0.001)
    }

    /// Meses com mãos, do mais recente para o mais antigo.
    public static func months(in dates: some Sequence<Date>, calendar: Calendar = .current) -> [ReportPeriod] {
        let keys = Set(dates.map { calendar.dateComponents([.year, .month], from: $0) })
        return keys.compactMap { c in c.year.flatMap { y in c.month.map { ReportPeriod.month(year: y, month: $0) } } }
            .sorted { $0.id > $1.id }
    }
}
