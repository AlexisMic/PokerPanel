import Foundation
import Testing
@testable import PokerCore

@Suite("Análise por street")
struct HandAnalysisTests {
    private func cards(_ text: String) -> [Card] {
        text.split(separator: " ").map { Card($0)! }
    }

    // MARK: Força da mão

    @Test(arguments: [
        ("Ah Kd", "Ac 7s 2d", HandStrength.Made.topPair),
        ("Ah 5d", "Ac 7s 2d", .topPairWeakKicker),
        ("Qh Qd", "Jc 7s 2d", .overpair),
        ("8h 8d", "Jc 7s 2d", .middlePair),
        ("3h 3d", "Jc 7s 5d", .bottomPair),
        ("7h 6d", "Jc 7s 2d", .middlePair),
        ("2h 6d", "Jc 7s 2d", .bottomPair),
        ("Jh 7d", "Jc 7s 2d", .twoPair),
        ("7h 7d", "Jc 7s 2d", .set),
        ("Ah 7d", "Jc 7s 7h", .trips),
        ("Ah Kd", "Jc Js 2d", .nothing),
        ("Ah Kd", "Jc Js 2d Ad", .topPair),
        ("9h 8d", "Tc 7s 6d", .straight),
        ("Ah 2h", "Kh 9h 4h", .flush),
        ("2c 3c", "Ah Kh Qh Jh Th", .nothing),
    ])
    func maoFeita(hole: String, board: String, expected: HandStrength.Made) throws {
        let strength = try #require(HandStrength(hole: cards(hole), board: cards(board)))
        #expect(strength.made == expected, "\(hole) em \(board)")
    }

    @Test func draws() throws {
        let fd = try #require(HandStrength(hole: cards("Ah 5h"), board: cards("Kh 9h 2c")))
        #expect(fd.draws == [.flushDraw])
        let oesd = try #require(HandStrength(hole: cards("9c 8d"), board: cards("7h 6s 2c")))
        #expect(oesd.draws.contains(.openEnded))
        let gutshot = try #require(HandStrength(hole: cards("9c 8d"), board: cards("Jh 7s 2c")))
        #expect(gutshot.draws == [.gutshot])
        // Sequência aberta só do board não é draw do Hero.
        let boardOnly = try #require(HandStrength(hole: cards("2c 2d"), board: cards("9h 8s 7c")))
        #expect(!boardOnly.draws.contains(.openEnded))
        // Carta repetida é recusada.
        #expect(HandStrength(hole: cards("Ah 7d"), board: cards("Jc 7s 7d")) == nil)
        // No river não há draw.
        #expect(HandStrength(hole: cards("Ah 5h"), board: cards("Kh 9h 2c 3d 4s"))?.draws.isEmpty == true)
    }

    // MARK: Equity contra range

    @Test func combosPorClasse() throws {
        #expect(Combo.combos(of: HoleCardClass("AKs")!).count == 4)
        #expect(Combo.combos(of: HoleCardClass("AKo")!).count == 12)
        #expect(Combo.combos(of: HoleCardClass("QQ")!).count == 6)
        #expect(ComboRange(try HandRange("QQ+, AKs")).combos.count == 22)
    }

    @Test func equityContraRange() throws {
        // AA contra KK: ~82% pré-flop.
        let aa = RangeEquity.equity(hero: cards("Ah Ad"), board: [], opponents: [ComboRange(try HandRange("KK"))], samples: 6_000)
        #expect(abs((aa ?? 0) - 0.82) < 0.03)
        // Mesma entrada, mesmo resultado.
        let again = RangeEquity.equity(hero: cards("Ah Ad"), board: [], opponents: [ComboRange(try HandRange("KK"))], samples: 6_000)
        #expect(aa == again)
        // Nuts no river: 100%.
        let nuts = RangeEquity.equity(hero: cards("Ah Kh"), board: cards("Qh Jh Th 2c 3d"),
                                      opponents: [ComboRange(try HandRange("22+, AKo"))])
        #expect(nuts == 1)
        // Range todo bloqueado: sem resposta.
        #expect(RangeEquity.equity(hero: cards("Ah Ad"), board: cards("As Ac 2d"), opponents: [ComboRange(try HandRange("AA"))]) == nil)
    }

    // MARK: Mãos reais

    @Test func todasAsMaosDosFixtures() {
        var decisions = 0
        for hand in HandFactsTests.hands.values {
            let analysis = HandAnalysis(hand: hand, samples: 400, precision: .fast)
            let heroActions = hand.streets.flatMap(\.actions).filter { $0.player == ParsedHand.heroName }
            #expect(analysis.decisions.count == heroActions.count, "\(hand.handID)")
            #expect(analysis.decisions.map(\.action) == heroActions, "\(hand.handID)")
            for decision in analysis.decisions {
                if let e = decision.equityVsRange { #expect((0...1).contains(e), "\(hand.handID)") }
                // Toda decisão tem veredito da ação, e todo bet ou raise, o do tamanho.
                let place = Comment(rawValue: "\(hand.handID) \(decision.street) \(decision.action)")
                #expect(decision.verdict != nil && decision.reason != nil && decision.basis != nil, place)
                #expect(decision.action.isAggressive == (decision.sizing != nil), place)
                if decision.basis == .approximate, decision.potOdds == nil { #expect(decision.verdict! < .mistake, place) }
                if decision.gto == nil, let sizing = decision.sizing { #expect(sizing.verdict < .mistake, place) }
                if let gto = decision.gto {
                    #expect(abs(gto.actionLoss + (gto.sizeLoss ?? 0) - gto.evLoss) < 1e-9, place)
                }
            }
            decisions += analysis.decisions.count
        }
        #expect(decisions > 200)
    }

    @Test func cbetDoHJComA7s() throws {
        // HJ abre A7s, BTN e BB pagam; flop 8h 7c 2s, Hero aposta 0.35 num pote de 0.74.
        let hand = try #require(HandFactsTests.hands["HD3163521593"])
        let analysis = HandAnalysis(hand: hand)
        let preflop = try #require(analysis.decisions.first)
        #expect(preflop.street == .preflop)
        #expect(preflop.verdict == .good)
        #expect(preflop.reason == .inRange)
        #expect(preflop.notes.contains(.role(.open)))
        // Open não "paga" nada: sem linha de preço.
        #expect(!preflop.notes.contains { if case .potOdds = $0 { true } else { false } })

        let flop = try #require(analysis.decisions(on: .flop).first)
        #expect(flop.notes.contains(.role(.cbet)))
        #expect(flop.notes.contains { if case let .strength(s) = $0 { s.made == .middlePair } else { false } })
        let size = flop.notes.lazy.compactMap { if case let .betSize(f) = $0 { f } else { nil } }.first
        #expect(abs((size ?? 0) - 0.35 / 0.74) < 0.001)
        #expect(flop.equityVsRange != nil)
        #expect(flop.verdict != nil)

        let context = try #require(analysis.streets.first { $0.street == .flop })
        #expect(context.opponents == 2)
        #expect(context.pot == Cents(74))
        #expect(context.board.count == 3)
    }

    @Test func openDoUTGComA2oForaDoRange() throws {
        let text = """
        Poker Hand #HDTEST00001: Hold'em No Limit ($0.05/$0.1) - 2026/12/01 18:50:38
        Table 'NLHBlue106' 6-max Seat #4 is the button
        Seat 1: Hero ($10 in chips)
        Seat 2: dbdb307d ($10 in chips)
        Seat 3: ddcc3be2 ($10 in chips)
        Seat 4: b2500c94 ($10 in chips)
        Seat 5: 971e72d4 ($10 in chips)
        Seat 6: 4aa647db ($10 in chips)
        971e72d4: posts small blind $0.05
        4aa647db: posts big blind $0.1
        *** HOLE CARDS ***
        Dealt to Hero [Ac 2h]
        Dealt to dbdb307d
        Dealt to ddcc3be2
        Dealt to b2500c94
        Dealt to 971e72d4
        Dealt to 4aa647db
        Hero: raises $0.15 to $0.25
        dbdb307d: folds
        ddcc3be2: folds
        b2500c94: folds
        971e72d4: folds
        4aa647db: folds
        Uncalled bet ($0.15) returned to Hero
        *** SHOWDOWN ***
        Hero collected $0.25 from pot
        *** SUMMARY ***
        Total pot $0.25 | Rake $0 | Jackpot $0 | Bingo $0 | Fortune $0 | Tax $0
        Seat 1: Hero collected ($0.25)
        Seat 2: dbdb307d folded before Flop (didn't bet)
        Seat 3: ddcc3be2 folded before Flop (didn't bet)
        Seat 4: b2500c94 (button) folded before Flop (didn't bet)
        Seat 5: 971e72d4 (small blind) folded before Flop
        Seat 6: 4aa647db (big blind) folded before Flop


        """
        let hand = try #require(Fixtures.parser.parse(text).hands.first)
        #expect(hand.heroPosition == .utg)
        let analysis = HandAnalysis(hand: hand)
        let decision = try #require(analysis.decisions.first)
        #expect(decision.verdict == .mistake)
        #expect(decision.reason == .tooLoose)
        let check = try #require(decision.notes.lazy.compactMap { if case let .preflop(c) = $0 { c } else { nil } }.first)
        #expect(check.hand == "A2o")
        #expect(check.expected == .fold)
        #expect(analysis.worstVerdict == .mistake)
    }

    @Test func equityContraCartasMostradas() {
        // Em toda mão com showdown heads-up, a decisão do river com equity vs mostradas é 0, 0.5 ou 1.
        var checked = 0
        for hand in HandFactsTests.hands.values where hand.boards.first?.count == 5 && hand.shownCards.count == 2 {
            let analysis = HandAnalysis(hand: hand, samples: 300, precision: .fast)
            for decision in analysis.decisions(on: .river) {
                for case let .equityVsShown(e) in decision.notes {
                    #expect(e == 0 || e == 0.5 || e == 1, "\(hand.handID)")
                    checked += 1
                }
            }
        }
        #expect(checked > 0)
    }
}
