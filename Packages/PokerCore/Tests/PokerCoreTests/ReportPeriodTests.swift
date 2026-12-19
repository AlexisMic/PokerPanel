import Foundation
import Testing
@testable import PokerCore

@Suite("Período")
struct ReportPeriodTests {
    static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Sao_Paulo")!
        return c
    }()

    static func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }

    @Test func mesFechado() {
        let range = ReportPeriod.month(year: 2026, month: 2).range(calendar: Self.calendar)
        #expect(range.contains(Self.date(2026, 2, 1, 0)))
        #expect(range.contains(Self.date(2026, 2, 28, 23)))
        #expect(!range.contains(Self.date(2026, 3, 1, 0)))
        #expect(!range.contains(Self.date(2026, 1, 31, 23)))
    }

    @Test func esteMesEUltimos7Dias() {
        let now = Self.date(2026, 12, 19)
        #expect(ReportPeriod.thisMonth.range(now: now, calendar: Self.calendar).contains(Self.date(2026, 12, 1, 0)))
        let week = ReportPeriod.last7Days.range(now: now, calendar: Self.calendar)
        #expect(week.contains(Self.date(2026, 12, 13)))
        #expect(!week.contains(Self.date(2026, 12, 11)))
    }

    @Test func mesesComMaos() {
        let months = ReportPeriod.months(in: [Self.date(2023, 1, 5), Self.date(2026, 12, 2), Self.date(2026, 12, 19), Self.date(2026, 7, 1)],
                                         calendar: Self.calendar)
        #expect(months.map(\.id) == ["2026-12", "2026-07", "2023-01"])
    }
}
