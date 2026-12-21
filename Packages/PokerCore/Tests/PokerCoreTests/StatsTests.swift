import Foundation
import Testing
@testable import PokerCore

@Suite("Stats: fatos por mão")
struct HandFactsTests {
    static let files = [
        "sessions/GG20261201-1801 - NLHBlue106 - 0.05 - 0.1 - 6max.txt",
        "sessions/GG20261202-2027 - NLHBlue111 - 0.05 - 0.1 - 6max.txt",
        "sessions/GG20261219-1140 - NLHBlue30 - 0.05 - 0.1 - 6max.txt",
    ]

    static let hands: [String: ParsedHand] = {
        var result: [String: ParsedHand] = [:]
        for file in files {
            let text = (try? Fixtures.text(file)) ?? ""
            for hand in Fixtures.parser.parse(text).hands { result[hand.handID] = hand }
        }
        return result
    }()

    static func facts(_ handID: String) throws -> StatCounts {
        HandFacts.extract(from: try #require(hands[handID]))
    }

    struct Case: Sendable, CustomTestStringConvertible {
        let handID: String
        let situation: String
        let present: [String]
        let absent: [String]
        var testDescription: String { "\(handID): \(situation)" }
    }

    @Test(arguments: [
        Case(handID: "HD3163524321", situation: "CO, fold sem ninguém abrir",
             present: ["hands", "hands_pos|CO", "rfi_opp|CO", "steal_opp"],
             absent: ["vpip", "pfr", "steal", "3bet_opp"]),
        Case(handID: "HD3163432958", situation: "BTN abre (steal) e ganha no showdown",
             present: ["vpip", "pfr", "rfi|BTN", "steal", "steal_opp", "saw_flop", "wtsd", "wsd"],
             absent: ["3bet_opp", "cbet_flop_opp"]),
        Case(handID: "HD3163522294", situation: "BB dá 3bet contra steal do BTN",
             present: ["3bet", "3bet_opp", "3bet|BB", "bb_vs_steal_opp", "bb_vs_steal_3bet", "bb_vs_BTN_open_3bet", "pfr"],
             absent: ["bb_vs_steal_fold", "steal_opp"]),
        Case(handID: "HD3163516483", situation: "BB folda contra abertura do SB",
             present: ["bb_vs_steal_opp", "bb_vs_steal_fold", "bb_vs_SB_open_fold"],
             absent: ["vpip"]),
        Case(handID: "HD3163433929", situation: "CO abre e folda para 3bet",
             present: ["steal", "vs_3bet_opp", "vs_3bet_fold", "vs_3bet_fold|CO", "4bet_opp"],
             absent: ["4bet", "vs_3bet_call"]),
        Case(handID: "HD3163517245", situation: "BTN c-bet flop HU e segundo barril",
             present: ["cbet_flop_opp", "cbet_flop", "cbet_flop_hu", "cbet_turn_opp", "cbet_turn", "cbet_river_opp", "af_betraise_flop", "af_betraise_turn"],
             absent: ["cbet_flop_mw", "f2cb_opp"]),
        Case(handID: "HD3163520211", situation: "c-bet multiway",
             present: ["cbet_flop", "cbet_flop_mw", "cbet_flop_opp_mw"],
             absent: ["cbet_flop_hu"]),
        Case(handID: "HD3163435015", situation: "BB paga a abertura e folda para a c-bet",
             present: ["f2cb_opp", "f2cb_fold", "saw_flop", "bb_vs_HJ_open_call"],
             absent: ["wtsd", "cbet_flop_opp"]),
        Case(handID: "HD3189617904", situation: "UTG paga 3bet e paga a c-bet em pote 3bet",
             present: ["vs_3bet_call", "f2cb_opp", "f2cb_call", "flop_hands_3bet"],
             absent: ["flop_hands_SRP"]),
        Case(handID: "HD3189617335", situation: "SB faz squeeze",
             present: ["squeeze_opp", "squeeze", "3bet", "sb_vs_open_3bet"],
             absent: []),
        Case(handID: "HD3163516539", situation: "SB folda para 3bet a frio",
             present: ["cold_vs_3bet_opp", "cold_vs_3bet_fold", "4bet_opp"],
             absent: ["3bet_opp", "vpip"]),
    ])
    func situation(_ test: Case) throws {
        let facts = try Self.facts(test.handID)
        for key in test.present { #expect(facts[key] == 1, "\(key) deveria ser 1") }
        for key in test.absent { #expect(facts[key] == 0, "\(key) deveria ser 0") }
    }

    @Test(arguments: [
        ("HD3163523738", false), // SB folda sem completar
        ("HD3163516483", false), // BB folda contra abertura do SB
        ("HD3163524321", false), // CO folda sem ninguém abrir
        ("HD3163433929", true),  // CO abre e folda para 3bet
        ("HD3163435015", true),  // BB paga a abertura e folda para a c-bet
        ("HD3163432958", true),  // BTN abre e vai ao showdown
    ])
    func activeHand(_ handID: String, expected: Bool) throws {
        #expect(HandFacts.isActive(try Self.facts(handID)) == expected)
    }

    @Test func activeHandsIncludeEveryVPIPHand() {
        let all = Self.hands.values.map { HandFacts.extract(from: $0) }
        let active = all.filter(HandFacts.isActive)
        #expect(active.count >= all.filter { $0["vpip"] > 0 }.count)
        #expect(active.count < all.count)
        #expect(all.filter { $0["wtsd"] > 0 }.allSatisfy(HandFacts.isActive))
    }

    @Test func netAndRakeUseTheHandsBigBlind() throws {
        let hand = try #require(Self.hands["HD3163432958"])
        let facts = HandFacts.extract(from: hand)
        #expect(facts.sum("net_bb") == Double(hand.heroNet.value) / Double(hand.bigBlind.value))
        #expect(facts.sum("net_usd") == Double(hand.heroNet.value) / 100)
        #expect(facts.sum("rake_paid_usd") > 0)
    }

    /// Números travados das 3 sessões anexadas, conferidos à mão por amostragem.
    @Test func sessionTotals() {
        let total = Self.hands.values.map { HandFacts.extract(from: $0) }.merged()
        let expected: [String: Int] = [
            "hands": 258, "vpip": 63, "pfr": 38, "3bet": 5, "3bet_opp": 92, "steal": 18, "steal_opp": 74,
            "cbet_flop": 7, "cbet_flop_opp": 12, "f2cb_fold": 1, "f2cb_opp": 4, "wtsd": 16, "wsd": 11,
            "saw_flop": 38, "af_betraise": 30, "af_call": 11, "bb_vs_steal_fold": 11, "bb_vs_steal_opp": 15,
            "vs_3bet_fold": 4, "vs_3bet_opp": 6,
        ]
        for (key, value) in expected { #expect(total[key] == value, "\(key)") }
        #expect(abs(total.sum("net_bb") - 73.5) < 0.001)
        #expect(total["hands_pos|BTN"] + total["hands_pos|CO"] + total["hands_pos|HJ"] + total["hands_pos|UTG"]
            + total["hands_pos|SB"] + total["hands_pos|BB"] == 258)
    }
}

@Suite("Stats: agregação")
struct StatCountsTests {
    @Test func mergeAddsCountsAndSums() {
        var a = StatCounts()
        a.increment("vpip", position: .btn)
        a.add("net_bb", 1.5)
        var b = StatCounts()
        b.increment("vpip")
        b.add("net_bb", -0.5)
        let total = [a, b].merged()
        #expect(total["vpip"] == 2)
        #expect(total["vpip|BTN"] == 1)
        #expect(total.sum("net_bb") == 1.0)
    }

    @Test func statValues() {
        let counts = StatCounts(
            counts: ["hands": 200, "vpip": 50, "hands_pos|BTN": 40, "vpip|BTN": 20, "af_betraise": 30, "af_call": 10],
            sums: ["net_bb": 10]
        )
        #expect(Stat.vpip.value(in: counts) == 0.25)
        #expect(Stat.aggressionFactor.value(in: counts) == 3)
        #expect(Stat.bbPer100.value(in: counts) == 5)
        #expect(Stat.threeBet.value(in: counts) == nil)
        #expect(Stat.vpip.sampleSize(in: counts) == 200)
        #expect(!Stat.vpip.hasEnoughSample(in: counts))
    }
}
