import Testing
@testable import PokerCore

@Suite("Casos especiais do GGPoker")
struct EdgeCaseTests {
    @Test func everyEdgeCaseParsesWithoutWarnings() throws {
        for file in try Fixtures.files(in: "edge-cases") {
            let output = Fixtures.parser.parse(try String(contentsOf: file, encoding: .utf8))
            #expect(output.hands.count == 1, "\(file.lastPathComponent)")
            for hand in output.hands {
                #expect(hand.warnings.isEmpty, "\(file.lastPathComponent): \(hand.warnings)")
            }
        }
    }

    @Test func runItTwicePreflopAllIn() throws {
        let output = Fixtures.parser.parse(try Fixtures.text("sessions/GG20261201-1801 - NLHBlue106 - 0.05 - 0.1 - 6max.txt"))
        let hand = try #require(output.hands.first { $0.handID == "HD3163522926" })
        #expect(hand.runCount == 2)
        #expect(hand.boards[0].map(\.description) == ["Kh", "3s", "6h", "4c", "Qs"])
        #expect(hand.boards[1].map(\.description) == ["7d", "6d", "Qc", "Ks", "8s"])
        #expect(hand.collected["d1b9ac46"] == Cents(367))
        #expect(hand.net(for: "d1b9ac46") == Cents(367 - 190))
        #expect(hand.net(for: "b2500c94") == Cents(-190))
    }

    @Test func runItTwiceHeroAfterFlop() throws {
        let hand = try Fixtures.singleHand("run-it-twice-hero")
        #expect(hand.runCount == 2)
        #expect(hand.boards.allSatisfy { $0.count == 5 })
        #expect(hand.boards[1].map(\.description) == ["Qd", "6c", "4d", "Ts", "8d"])
        #expect(hand.collected["Hero"] == Cents(328))
    }

    /// `SECOND Board [9d 2h]` traz só as cartas novas; o board completo vem dos cabeçalhos de street.
    @Test func runItThreeTimes() throws {
        let hand = try Fixtures.singleHand("run-it-three-times")
        #expect(hand.runCount == 3)
        #expect(hand.boards.map { $0.map(\.description).joined(separator: " ") } == [
            "Jh 2d Th 9c Ks", "Jh 2d Th 9d 2h", "Jh 2d Th 3d Jc",
        ])
        #expect(hand.collected["55921623"] == Cents(218 + 216 + 216))
        #expect(hand.heroNet == .zero)
    }

    /// Sem linha de side pot: o vencedor recebe uma linha `collected` por pote.
    @Test func sidePotHeroWinsMainAndSide() throws {
        let hand = try Fixtures.singleHand("sidepot-hero-wins-main-and-side")
        #expect(hand.collected["Hero"] == Cents(925))
        #expect(hand.invested["Hero"] == Cents(365))
        #expect(hand.heroNet == Cents(560))
    }

    @Test func sidePotThreeAllInsHeroLoses() throws {
        let hand = try Fixtures.singleHand("sidepot-3-allins-hero-loses-2023")
        #expect(hand.uncalledReturned["Hero"] == Cents(233))
        #expect(hand.heroNet == Cents(-(87 + 903 - 233)))
        #expect(hand.collected["5e46cfa"] == Cents(2083))
        #expect(hand.heroPosition == .sb)
    }

    /// AK x AK: Hero coleta metade do pote e recebe o complemento do cashout.
    @Test func heroCashoutChopReceives() throws {
        let hand = try Fixtures.singleHand("ev-cashout-hero-receives-chop")
        #expect(hand.cashouts == [.chose(player: "Hero"), .received(player: "Hero", amount: Cents(182))])
        #expect(hand.collected["Hero"] == Cents(950))
        #expect(hand.invested["Hero"] == Cents(1000))
        #expect(hand.heroNet == Cents(132))
    }

    @Test func heroCashoutPaysRisk() throws {
        let hand = try Fixtures.singleHand("ev-cashout-hero-pays-risk-2023")
        #expect(hand.cashouts.contains(.paidRisk(player: "Hero", amount: Cents(282))))
        #expect(hand.invested["Hero"] == Cents(104 + 488))
        #expect(hand.heroNet == Cents(1130 - 282 - 592))
    }

    @Test func opponentCashoutLoserReceives() throws {
        let hand = try Fixtures.singleHand("ev-cashout-loser-receives")
        #expect(hand.net(for: "ba09713e") == .zero)
        #expect(hand.collected["d82da239"] == Cents(912))
    }

    @Test func cashoutInSessionFile() throws {
        let output = Fixtures.parser.parse(try Fixtures.text("sessions/GG20261219-1140 - NLHBlue30 - 0.05 - 0.1 - 6max.txt"))
        let hand = try #require(output.hands.first { $0.handID == "HD3189620307" })
        #expect(hand.cashouts == [.chose(player: "c0aa8e11"), .paidRisk(player: "c0aa8e11", amount: Cents(26))])
        #expect(hand.collected["c0aa8e11"] == Cents(757))
        #expect(hand.net(for: "c0aa8e11") == Cents(757 - 26 - 398))
    }

    @Test func missedBlindIsDeadMoney() throws {
        let hand = try Fixtures.singleHand("missed-blind")
        let missed = try #require(hand.posts.first { $0.kind == .missedBlind })
        #expect(missed.player == "69d485c7")
        #expect(missed.amount == Cents(5))
        #expect(missed.isDead)
    }

    @Test func straddleCountsAsLiveBet() throws {
        let hand = try Fixtures.singleHand("straddle-2023")
        #expect(hand.posts.contains(Post(player: "df06c182", kind: .straddle, amount: Cents(20))))
        #expect(hand.invested["df06c182"] == Cents(5))
        #expect(hand.heroNet == Cents(-5))
    }

    @Test func timeBankCardMovesMoneyOutsideThePot() throws {
        let hand = try Fixtures.singleHand("time-bank-card")
        #expect(hand.timeBank["5e604ab9"] == Cents(-10))
        #expect(hand.timeBank["54f73647"] == Cents(3))
        #expect(hand.timeBank["Hero"] == nil)
        #expect(hand.net(for: "54f73647") == Cents(213 + 3 - 113))
    }

    /// 2023: cabeçalho com dois espaços e resumo sem `| Tax`.
    @Test func legacyFormat() throws {
        let hand = try Fixtures.singleHand("legacy-2023-format")
        #expect(hand.handID == "HD1076178301")
        #expect(hand.pot.otherFees["Tax"] == nil)
        #expect(hand.pot.rake == Cents(2))
        #expect(hand.collected["b386d7dd"] == Cents(38))
    }

    @Test func rejectsTournamentsAndOtherGames() {
        let text = """
        Poker Hand #TM5012345678: Tournament #123456, Daily Special Hold'em No Limit - Level3(25/50) - 2026/12/01 19:13:36
        Table '12' 8-max Seat #1 is the button

        Poker Hand #RC1234567890: Hold'em No Limit ($0.05/$0.1) - 2026/12/01 19:13:36
        Table 'RushAndCash' 6-max Seat #1 is the button

        Poker Hand #HD1234567890: Pot Limit Omaha ($0.05/$0.1) - 2026/12/01 19:13:36
        Table 'PLO' 6-max Seat #1 is the button
        """
        let output = Fixtures.parser.parse(text)
        #expect(output.hands.isEmpty)
        #expect(output.rejected.map(\.reason) == [
            .tournament, .unsupportedGame("Hold'em No Limit"), .unsupportedGame("Pot Limit Omaha"),
        ])
    }

    @Test func unknownLineBecomesWarning() throws {
        var text = try Fixtures.text("edge-cases/legacy-2023-format.txt")
        text = text.replacingOccurrences(of: "*** SHOWDOWN ***", with: "b386d7dd: does something new\n*** SHOWDOWN ***")
        let hand = try #require(Fixtures.parser.parse(text).hands.first)
        #expect(hand.warnings.contains { if case .unknownLine = $0.kind { true } else { false } })
    }

    @Test func handlesWindowsLineEndingsAndBOM() throws {
        let text = "\u{FEFF}" + (try Fixtures.text("edge-cases/legacy-2023-format.txt")).replacingOccurrences(of: "\n", with: "\r\n")
        let hand = try #require(Fixtures.parser.parse(text).hands.first)
        #expect(hand.warnings.isEmpty)
    }
}
