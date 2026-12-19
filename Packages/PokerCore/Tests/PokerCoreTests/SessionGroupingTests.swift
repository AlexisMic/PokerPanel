import Foundation
import Testing
@testable import PokerCore

@Suite("Agrupamento de sessões")
struct SessionGroupingTests {
    @Test func splitsOnGapsLongerThanThirtyMinutes() {
        let base = Date(timeIntervalSince1970: 1_000_000)
        let hands: [(id: String, playedAt: Date)] = [
            ("c", base.addingTimeInterval(29 * 60)),
            ("a", base),
            ("b", base.addingTimeInterval(60)),
            ("d", base.addingTimeInterval(29 * 60 + 31 * 60)),
        ]
        let groups = SessionGrouping.group(hands)
        #expect(groups.map(\.handIDs) == [["a", "b", "c"], ["d"]])
        #expect(groups[0].start == base)
        #expect(groups[0].end == base.addingTimeInterval(29 * 60))
    }

    @Test func emptyInput() {
        #expect(SessionGrouping.group([(id: String, playedAt: Date)]()).isEmpty)
    }

    /// As 3 sessões anexadas são de dias diferentes; cada arquivo vira uma sessão.
    @Test func sessionFixturesBecomeThreeSessions() throws {
        var hands: [(id: String, playedAt: Date)] = []
        for file in try Fixtures.files(in: "sessions") {
            hands += Fixtures.parser.parse(try String(contentsOf: file, encoding: .utf8)).hands.map { ($0.handID, $0.playedAt) }
        }
        let groups = SessionGrouping.group(hands)
        #expect(groups.count == 3)
        #expect(groups.map(\.handIDs.count).reduce(0, +) == 258)
    }
}
