import Foundation

/// Filtro de período do dashboard. As datas das mãos já estão no fuso escolhido no parser.
public enum ReportPeriod: Hashable, Sendable, Identifiable {
    case all
    /// Dia da última sessão jogada (não o calendário de hoje: um dia sem mãos deixaria o dashboard vazio).
    case lastPlayedDay
    case last7Days
    case last30Days
    case thisMonth
    case thisYear
    case month(year: Int, month: Int)
    /// Do início de `from` ao fim de `to`, inclusive. A ordem dos dias não importa.
    case custom(from: CalendarDay, to: CalendarDay)

    public var id: String {
        switch self {
        case .all: "all"
        case .lastPlayedDay: "last-day"
        case .last7Days: "7d"
        case .last30Days: "30d"
        case .thisMonth: "month"
        case .thisYear: "year"
        case let .month(year, month): String(format: "%04d-%02d", year, month)
        case let .custom(from, to): "custom-\(from.id)-\(to.id)"
        }
    }

    /// Intervalo fechado `[start, end]`.
    ///
    /// - Parameter lastSession: início e fim da sessão mais recente, para `.lastPlayedDay`. O intervalo vai da
    ///   meia-noite do dia em que ela começou ao fim do dia em que terminou, então uma sessão que passa da
    ///   meia-noite entra inteira, junto com as outras sessões daquele dia. Sem sessões, vale o dia de `now`.
    public func range(now: Date = .now, lastSession: ClosedRange<Date>? = nil, calendar: Calendar = .current) -> ClosedRange<Date> {
        switch self {
        case .all:
            return Date.distantPast...Date.distantFuture
        case .lastPlayedDay:
            let session = lastSession ?? now...now
            let start = Self.interval(of: .day, containing: session.lowerBound, calendar: calendar).lowerBound
            let end = Self.interval(of: .day, containing: session.upperBound, calendar: calendar).upperBound
            return start...end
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
        case let .custom(from, to):
            let (first, last) = from <= to ? (from, to) : (to, from)
            let start = Self.interval(of: .day, containing: first.date(calendar: calendar), calendar: calendar).lowerBound
            let end = Self.interval(of: .day, containing: last.date(calendar: calendar), calendar: calendar).upperBound
            return start...end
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

/// Dia do calendário sem hora nem fuso: o período personalizado vale "de 1 a 15 de dezembro" em qualquer fuso
/// que o app use para as mãos.
public struct CalendarDay: Hashable, Sendable, Comparable {
    public let year: Int
    public let month: Int
    public let day: Int

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    public init(_ date: Date, calendar: Calendar = .current) {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: components.year ?? 1970, month: components.month ?? 1, day: components.day ?? 1)
    }

    /// Meia-noite do dia no calendário dado.
    public func date(calendar: Calendar = .current) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day)) ?? .distantPast
    }

    public var id: String { String(format: "%04d-%02d-%02d", year, month, day) }

    public static func < (lhs: CalendarDay, rhs: CalendarDay) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }
}
