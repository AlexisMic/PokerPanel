import Testing
@testable import PokerCore

@Suite("Ranges de pré-flop")
struct RangesTests {
    @Test func cento169Classes() {
        #expect(HoleCardClass.all.count == 169)
        #expect(Set(HoleCardClass.all.map(\.index)) == Set(0..<169))
        #expect(HoleCardClass.all.reduce(0) { $0 + $1.combos } == 1_326)
        for c in HoleCardClass.all { #expect(HoleCardClass(c.description) == c) }
        #expect(HoleCardClass(cards: [Card("Td")!, Card("Jh")!])?.description == "JTo")
        #expect(HoleCardClass(cards: [Card("7s")!, Card("6s")!])?.description == "76s")
        #expect(HoleCardClass(cards: [Card("Qc")!, Card("Qd")!])?.description == "QQ")
    }

    @Test(arguments: [
        ("66+", "66, 77, 88, 99, TT, JJ, QQ, KK, AA"),
        ("KTs+", "KTs, KJs, KQs"),
        ("AJo+", "AJo, AQo, AKo"),
        ("77-99", "77, 88, 99"),
        ("A5s-A2s", "A2s, A3s, A4s, A5s"),
        ("KQ", "KQs, KQo"),
    ])
    func notacao(notation: String, expected: String) throws {
        let parsed = Set(try RangeNotation.parse(notation).map(\.description))
        #expect(parsed == Set(expected.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }))
    }

    @Test func notacaoInvalida() {
        #expect(throws: RangeNotation.ParseError.self) { try RangeNotation.parse("AKx") }
        #expect(throws: RangeNotation.ParseError.self) { try RangeNotation.parse("77-AKs") }
    }

    /// O núcleo não passa do teto da faixa e núcleo + limítrofe alcança o piso: assim uma mão normal da faixa
    /// nunca vira desvio. Faixas do NL10_6max_preflop_and_benchmarks.md (as mesmas do prompt).
    @Test(arguments: [(Position.utg, 14.0, 16.0), (.hj, 18, 20), (.co, 26, 29), (.btn, 43, 48), (.sb, 38, 45)])
    func faixasDeRFI(position: Position, low: Double, high: Double) throws {
        let range = try #require(PreflopRanges.rfi(position))
        #expect(range.core.percent <= high)
        #expect(range.all.percent >= low)
    }

    @Test(arguments: [(Position.utg, 18.0, 22.0), (.hj, 22, 26), (.co, 28, 33), (.btn, 38, 45), (.sb, 45, 55)])
    func defesaDoBB(opener: Position, low: Double, high: Double) throws {
        let (threeBet, call) = try #require(PreflopRanges.vsOpen(hero: .bb, opener: opener))
        #expect(threeBet.core.union(call.core).percent <= high)
        #expect(threeBet.all.union(call.all).percent >= low)
    }

    @Test func spotsQueNaoExistem() {
        #expect(PreflopRanges.rfi(.bb) == nil)
        #expect(PreflopRanges.vsOpen(hero: .utg, opener: .hj) == nil)
        #expect(PreflopRanges.vsOpen(hero: .co, opener: .btn) == nil)
        for hero in Position.allCases {
            for opener in Position.allCases where opener.seatOrder < hero.seatOrder && hero != .utg {
                #expect(PreflopRanges.vsOpen(hero: hero, opener: opener) != nil, "\(hero) vs \(opener)")
            }
        }
    }

    /// Nas mãos reais, o classificador concorda com os contadores de RFI e 3bet do HandFacts.
    @Test func classificadorBateComAsStats() {
        var checked = 0
        var verdicts: [PreflopCheck.Verdict: Int] = [:]
        for hand in CoachTests.hands {
            guard let check = PreflopClassifier.check(hand) else { continue }
            checked += 1
            verdicts[check.verdict, default: 0] += 1
            let facts = HandFacts.extract(from: hand)
            let pos = check.position.rawValue
            #expect(check.hand == HoleCardClass(cards: hand.heroCards)?.description)
            switch check.spot {
            case .rfi:
                #expect(facts["rfi_opp|\(pos)"] == 1, "\(hand.handID)")
                #expect((facts["rfi|\(pos)"] == 1) == (check.action == .raise), "\(hand.handID)")
                #expect((facts["open_limp|\(pos)"] == 1) == (check.action == .limp), "\(hand.handID)")
            case .vsOpen:
                #expect(facts["vs_open_noCaller_opp|\(pos)"] == 1, "\(hand.handID)")
                let verb = check.action == .raise ? "3bet" : check.action == .call ? "call" : "fold"
                #expect(facts["vs_open_\(verb)|\(pos)"] == 1, "\(hand.handID)")
            }
        }
        #expect(checked > 100)
        #expect(verdicts.count >= 3)
    }

    @Test func verditos() throws {
        // RFI do BTN: 76s é núcleo, 72o é fora, 98o é limítrofe.
        let btn = try #require(PreflopRanges.rfi(.btn))
        #expect(btn.core.contains(HoleCardClass("76s")!))
        #expect(!btn.all.contains(HoleCardClass("72o")!))
        #expect(btn.borderline.contains(HoleCardClass("98o")!))
        // BB contra BTN defende K8o; contra UTG não.
        #expect(PreflopRanges.vsOpen(hero: .bb, opener: .btn)!.call.all.contains(HoleCardClass("K8o")!))
        #expect(!PreflopRanges.vsOpen(hero: .bb, opener: .utg)!.call.all.contains(HoleCardClass("K8o")!))
    }
}
