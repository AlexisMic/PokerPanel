import Foundation
import Testing
@testable import PokerCore

@Suite("Arquivos de sessão reais")
struct SessionFixtureTests {
    @Test func allSessionHandsParseWithoutWarnings() throws {
        var total = 0
        for file in try Fixtures.files(in: "sessions") {
            let output = Fixtures.parser.parse(try String(contentsOf: file, encoding: .utf8))
            #expect(output.rejected.isEmpty, "\(file.lastPathComponent)")
            for hand in output.hands {
                #expect(hand.warnings.isEmpty, "\(hand.handID): \(hand.warnings)")
            }
            total += output.hands.count
        }
        #expect(total == 258)
    }

    @Test func handsAreSortedOldestFirstAndUnique() throws {
        let output = Fixtures.parser.parse(try Fixtures.text("sessions/GG20261201-1801 - NLHBlue106 - 0.05 - 0.1 - 6max.txt"))
        #expect(output.hands.count == 131)
        #expect(zip(output.hands, output.hands.dropFirst()).allSatisfy { $0.playedAt <= $1.playedAt })
        #expect(Set(output.hands.map(\.handID)).count == output.hands.count)
    }

    /// O summary JSON registra 18 mãos em 2026-12-02, IDs 3165172825...3165174241.
    @Test func matchesSummaryJSONDay() throws {
        let output = Fixtures.parser.parse(try Fixtures.text("sessions/GG20261202-2027 - NLHBlue111 - 0.05 - 0.1 - 6max.txt"))
        let numbers = output.hands.compactMap { Int($0.handID.dropFirst(2)) }
        #expect(numbers.count == 18)
        #expect(numbers.min() == 3_165_172_825)
        #expect(numbers.max() == 3_165_174_241)
    }

    @Test func headerAndTimestamp() throws {
        let output = Fixtures.parser.parse(try Fixtures.text("sessions/GG20261201-1801 - NLHBlue106 - 0.05 - 0.1 - 6max.txt"))
        let hand = try #require(output.hands.first { $0.handID == "HD3163524321" })
        #expect(hand.rawTimestamp == "2026/12/01 19:13:36")
        #expect(hand.smallBlind == Cents(5))
        #expect(hand.bigBlind == Cents(10))
        #expect(hand.tableName == "NLHBlue106")
        #expect(hand.maxSeats == 6)
        #expect(hand.buttonSeat == 2)
        #expect(hand.heroCards.map(\.description) == ["4s", "3h"])

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Sao_Paulo")!
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: hand.playedAt)
        #expect([parts.year, parts.month, parts.day, parts.hour, parts.minute, parts.second] == [2026, 12, 1, 19, 13, 36])
    }

    /// 4 jogadores, botão no assento 2: SB 3, BB 4, Hero no assento 1 fica CO.
    @Test func positionsShortHanded() throws {
        let output = Fixtures.parser.parse(try Fixtures.text("sessions/GG20261201-1801 - NLHBlue106 - 0.05 - 0.1 - 6max.txt"))
        let hand = try #require(output.hands.first { $0.handID == "HD3163524321" })
        #expect(hand.tableSize == 4)
        #expect(hand.position(of: "dbdb307d") == .btn)
        #expect(hand.position(of: "58b8642d") == .sb)
        #expect(hand.position(of: "b2500c94") == .bb)
        #expect(hand.heroPosition == .co)
        #expect(hand.heroNet == .zero)
    }

    /// Mesa cheia, botão no assento 1: Hero é o BTN e o resto segue a ordem horária.
    @Test func positionsSixHanded() throws {
        let output = Fixtures.parser.parse(try Fixtures.text("sessions/GG20261201-1801 - NLHBlue106 - 0.05 - 0.1 - 6max.txt"))
        let hand = try #require(output.hands.first { $0.handID == "HD3163522926" })
        #expect(hand.tableSize == 6)
        #expect(hand.heroPosition == .btn)
        #expect(hand.position(of: "dbdb307d") == .sb)
        #expect(hand.position(of: "58b8642d") == .bb)
        #expect(hand.position(of: "b2500c94") == .utg)
        #expect(hand.position(of: "d1b9ac46") == .hj)
        #expect(hand.position(of: "4aa647db") == .co)
    }

    @Test func uncalledBetIsReturned() throws {
        let output = Fixtures.parser.parse(try Fixtures.text("sessions/GG20261201-1801 - NLHBlue106 - 0.05 - 0.1 - 6max.txt"))
        let hand = try #require(output.hands.first { $0.handID == "HD3163524321" })
        #expect(hand.uncalledReturned["58b8642d"] == Cents(20))
        #expect(hand.invested["58b8642d"] == Cents(10))
        #expect(hand.net(for: "58b8642d") == Cents(10))
        #expect(hand.net(for: "b2500c94") == Cents(-10))
    }

    @Test func preflopActionsAreRecorded() throws {
        let output = Fixtures.parser.parse(try Fixtures.text("sessions/GG20261201-1801 - NLHBlue106 - 0.05 - 0.1 - 6max.txt"))
        let hand = try #require(output.hands.first { $0.handID == "HD3163524321" })
        let preflop = hand.actions(on: .preflop)
        #expect(preflop.map(\.kind) == [.fold, .fold, .raise, .fold])
        #expect(preflop[2].amount == Cents(20))
        #expect(preflop[2].toAmount == Cents(30))
        #expect(hand.posts.map(\.kind) == [.smallBlind, .bigBlind])
    }
}
