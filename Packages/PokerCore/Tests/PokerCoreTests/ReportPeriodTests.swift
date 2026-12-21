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

    @Test func personalizadoIncluiOsDiasDasPontas() {
        let first = CalendarDay(year: 2026, month: 12, day: 1)
        let last = CalendarDay(year: 2026, month: 12, day: 15)
        let range = ReportPeriod.custom(from: first, to: last).range(calendar: Self.calendar)
        #expect(range.contains(Self.date(2026, 12, 1, 0)))
        #expect(range.contains(Self.calendar.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 23, minute: 59, second: 59))!))
        #expect(!range.contains(Self.date(2026, 12, 16, 0)))
        #expect(!range.contains(Self.calendar.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 23, minute: 59))!))
        // Ordem invertida dá o mesmo intervalo; um dia só também funciona.
        #expect(ReportPeriod.custom(from: last, to: first).range(calendar: Self.calendar) == range)
        let single = ReportPeriod.custom(from: last, to: last).range(calendar: Self.calendar)
        #expect(single.contains(Self.date(2026, 12, 15, 0)) && !single.contains(Self.date(2026, 12, 14, 23)))
        #expect(ReportPeriod.custom(from: first, to: last).id == "custom-2026-12-01-2026-12-15")
        #expect(CalendarDay(Self.date(2026, 12, 15, 23), calendar: Self.calendar) == last)
    }

    @Test func mesesComMaos() {
        let months = ReportPeriod.months(in: [Self.date(2023, 1, 5), Self.date(2026, 12, 2), Self.date(2026, 12, 19), Self.date(2026, 7, 1)],
                                         calendar: Self.calendar)
        #expect(months.map(\.id) == ["2026-12", "2026-07", "2023-01"])
    }

    @Test func ultimoDiaJogadoUsaADataDaUltimaSessao() {
        let now = Self.date(2026, 12, 21, 15)
        let session = Self.date(2026, 12, 19, 11)...Self.date(2026, 12, 19, 13)
        let day = ReportPeriod.lastPlayedDay.range(now: now, lastSession: session, calendar: Self.calendar)
        #expect(day.contains(Self.date(2026, 12, 19, 0)))
        #expect(day.contains(Self.date(2026, 12, 19, 23)))
        #expect(!day.contains(Self.date(2026, 12, 18, 23)))
        #expect(!day.contains(Self.date(2026, 12, 20, 0)))
        #expect(!day.contains(now))
    }

    @Test func ultimoDiaJogadoIncluiSessaoQuePassaDaMeiaNoite() {
        let session = Self.date(2026, 12, 19, 23)...Self.date(2026, 12, 20, 1)
        let day = ReportPeriod.lastPlayedDay.range(lastSession: session, calendar: Self.calendar)
        #expect(day.contains(Self.date(2026, 12, 19, 0)))
        #expect(day.contains(Self.date(2026, 12, 20, 23)))
        #expect(!day.contains(Self.date(2026, 12, 21, 0)))
    }

    @Test func ultimoDiaJogadoSemMaosCaiNoDiaDeHoje() {
        let now = Self.date(2026, 12, 19, 22)
        let day = ReportPeriod.lastPlayedDay.range(now: now, calendar: Self.calendar)
        #expect(day.contains(Self.date(2026, 12, 19, 0)))
        #expect(day.contains(Self.date(2026, 12, 19, 23)))
        #expect(!day.contains(Self.date(2026, 12, 18, 23)))
        #expect(!day.contains(Self.date(2026, 12, 20, 0)))
    }

    @Test func timestampBrutoNoFusoDado() throws {
        let lisbon = try #require(TimeZone(identifier: "Europe/Lisbon"))
        let saoPaulo = try #require(TimeZone(identifier: "America/Sao_Paulo"))
        let inLisbon = try #require(GGParser.date(fromTimestamp: "2026/12/19 12:42:52", timeZone: lisbon))
        let inSaoPaulo = try #require(GGParser.date(fromTimestamp: "2026/12/19 12:42:52", timeZone: saoPaulo))
        #expect(inSaoPaulo.timeIntervalSince(inLisbon) == 3 * 3600)
        #expect(GGParser.date(fromTimestamp: "lixo", timeZone: lisbon) == nil)

        let hand = try #require(Fixtures.parser.parse(try Fixtures.text("sessions/GG20261219-1140 - NLHBlue30 - 0.05 - 0.1 - 6max.txt")).hands.first)
        #expect(GGParser.date(fromTimestamp: hand.rawTimestamp, timeZone: Fixtures.parser.options.timeZone) == hand.playedAt)
    }
}
