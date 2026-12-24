import Foundation
import Testing
@testable import PokerCore

/// Mãos que o modelo antigo lia errado: cada aposta cortava o range do vilão pela força bruta, sem sobrar blefe.
@Suite("Leitura GTO pós-flop")
struct PostflopReadTests {
    /// AJ em pote 3betado contra o SB, all-in no river em J-A-5-Q-5. Ações da mão real, com nomes trocados.
    static let ajHand = """
    Poker Hand #HDTEST00002: Hold'em No Limit ($0.05/$0.1) - 2026/12/21 18:50:38
    Table 'NLHBlue106' 6-max Seat #4 is the button
    Seat 1: Hero ($10 in chips)
    Seat 2: aaaa0002 ($6.47 in chips)
    Seat 3: aaaa0003 ($14.52 in chips)
    Seat 4: aaaa0004 ($10 in chips)
    Seat 5: aaaa0005 ($13.44 in chips)
    Seat 6: aaaa0006 ($10.43 in chips)
    aaaa0005: posts small blind $0.05
    aaaa0006: posts big blind $0.1
    *** HOLE CARDS ***
    Dealt to Hero [Js Ah]
    Dealt to aaaa0002
    Dealt to aaaa0003
    Dealt to aaaa0004
    Dealt to aaaa0005
    Dealt to aaaa0006
    Hero: raises $0.16 to $0.26
    aaaa0002: folds
    aaaa0003: folds
    aaaa0004: folds
    aaaa0005: raises $0.47 to $0.73
    aaaa0006: folds
    Hero: calls $0.47
    *** FLOP *** [Jc Ac 5d]
    aaaa0005: bets $0.52
    Hero: raises $0.87 to $1.39
    aaaa0005: calls $0.87
    *** TURN *** [Jc Ac 5d] [Qh]
    aaaa0005: checks
    Hero: bets $2.17
    aaaa0005: calls $2.17
    *** RIVER *** [Jc Ac 5d Qh] [5h]
    aaaa0005: bets $9.15 and is all-in
    Hero: calls $5.71 and is all-in
    Uncalled bet ($3.44) returned to aaaa0005
    aaaa0005: shows [Qd As] (two pair, Aces and Queens)
    Hero: shows [Js Ah] (two pair, Aces and Jacks)
    *** SHOWDOWN ***
    aaaa0005 collected $19 from pot
    *** SUMMARY ***
    Total pot $20.1 | Rake $1 | Jackpot $0.1 | Bingo $0 | Fortune $0 | Tax $0
    Board [Jc Ac 5d Qh 5h]
    Seat 1: Hero showed [Js Ah] and lost with two pair, Aces and Jacks
    Seat 5: aaaa0005 (small blind) showed [Qd As] and won ($19) with two pair, Aces and Queens


    """

    @Test func ajNoPote3betado() throws {
        let hand = try #require(Fixtures.parser.parse(Self.ajHand).hands.first)
        // Menos rivers que o app, para o teste não demorar; o veredito tem que ser o mesmo.
        let analysis = HandAnalysis(hand: hand, precision: SolverPrecision(flopBudget: 25_000, maxIterations: 100, target: 0.005))
        // AJo fora de qualquer range de continuar contra 3bet do SB. Contra o 3bet do solver (o dobro da tabela antiga, que
        // custava 2,1 bb) falta pouco para o preço: o GTOpen com este tamanho de 3bet dá 0,4 bb de perda.
        let call = analysis.decisions(on: .preflop)[1]
        #expect(call.reason == .callCloseToOdds)
        // UTG contra o SB joga em posição: a realização é a de quem está em posição.
        let raw = try #require(call.equityVsRange), realized = try #require(call.priceEquity)
        #expect(abs(realized / raw - PreflopPrice.realization(try #require(HoleCardClass(cards: hand.heroCards)), inPosition: true)) < 0.001)
        #expect(call.verdict == .fine && call.severity == nil)
        #expect((0.2...0.8).contains(try #require(call.evLossBB)))
        // A realização já desconta o rake, então o preço é o bruto: 4,7 / 15,6.
        #expect(abs(try #require(call.potOdds) - 0.3013) < 0.001)

        for street in [Street.flop, .turn, .river] {
            let decision = try #require(analysis.decisions(on: street).first)
            #expect(decision.strength?.made == .twoPair, "\(street)")
            #expect(decision.gto != nil, "\(street)")
            #expect(decision.verdict == .good || decision.verdict == .fine, "\(street)")
        }
        // Era 0,0%: o range do vilão só tinha full house. Com blefes na proporção do equilíbrio, fica perto do preço.
        let river = try #require(analysis.decisions(on: .river).first)
        let equity = try #require(river.equityVsRange), needed = try #require(river.potOdds)
        #expect((0.2...0.42).contains(equity))
        // All-in de 91,5 bb contra 57,1 bb: o preço é o da aposta efetiva, já sem o US$ 1 de rake e o US$ 0,10 de
        // jackpot que o GG tirou desta mão: 5,71 / 19,00. Era 24,3%, com a aposta inteira.
        #expect(abs(needed - 0.3005) < 0.0005)
        #expect(!decisionHasPrice(analysis, .flop) && !decisionHasPrice(analysis, .turn)) // raise e aposta não têm preço
        #expect(river.toCall == Cents(571))
        #expect(river.potBefore == Cents(1439))

        // O coach recebe a mão feita certa em cada street.
        let export = CoachExport.keyHand(hand, analysis: analysis)
        let lines = try #require(export.decisions)
        #expect(lines.map(\.street) == ["preflop", "flop", "turn", "river"])
        #expect(lines.dropFirst().allSatisfy { $0.made == "two_pair" && $0.source == "solver" })
        #expect(lines.map(\.action) == ["c4.7", "r13.9", "b21.7", "c57.1"])
        #expect(CoachExport.keyHand(hand).decisions == nil)
        // A linha também: "b57.1 ai", não "b91.5 ai". E o Hero (UTG) age depois do SB.
        #expect(export.line.contains("SB b57.1 ai, H(UTG) c57.1 ai"))
        #expect(!export.line.contains("91.5"))
        #expect(export.postflopPosition == "ip")
        #expect(export.preflopRaise == "3bet")
        // Do adversário vai a mão feita e a equity, nunca as cartas.
        #expect(export.outcome?.villainMade["SB"] == ["flop": "top_pair", "turn": "two_pair", "river": "two_pair"])
        #expect(export.outcome?.heroEquity?["river"] == 0)
        let json = String(decoding: try JSONEncoder().encode(export), as: UTF8.self)
        #expect(!json.contains("Qd") && !json.contains("As\""))
        #expect(lines[0].severity == nil)
        #expect((0.2...0.8).contains(try #require(lines[0].evLossBB)))
    }

    @Test func apostaPequenaNaoDerrubaAEquity() throws {
        // TT em 9-2-7 num squeeze a três: um c-bet de 25% do pote derrubava a equity pela metade.
        let hand = try #require(HandFactsTests.hands["HD3189620823"])
        let flop = HandAnalysis(hand: hand).decisions(on: .flop)
        let before = try #require(flop[0].equityVsRange), after = try #require(flop[1].equityVsRange)
        #expect(flop.allSatisfy { $0.gto == nil })
        #expect(after > before * 0.65)
    }

    @Test func todaApostaDeixaBlefeEValorNoRange() throws {
        let board = "Ah 7c 2d".split(separator: " ").map { Card($0)! }
        let range = ComboRange(try HandRange("22+, A2s+, KTs+, ATo+, KQo"))
        for (action, size) in [(Action.Kind.bet, 0.3), (.bet, 0.7), (.bet, 1.5), (.raise, 0.7), (.call, 0.7), (.check, 0)] {
            let updated = PostflopModel.update(range, action: action, potFraction: size, closes: false, board: board)
            func share(_ name: String) -> Double {
                updated.combos.filter { HoleCardClass(cards: $0.cards)?.description == name }.reduce(0) { $0 + $1.weight }
            }
            #expect(share("77") > 0 && share("KQo") > 0, "\(action) \(size)")
        }
    }

    private func decisionHasPrice(_ analysis: HandAnalysis, _ street: Street) -> Bool {
        analysis.decisions(on: street).contains { $0.potOdds != nil }
    }

    @Test func rakeDoGG() {
        let nl10 = GGRake(bigBlind: Cents(10), players: 6)
        // Mão do AJ: pote de US$ 20,10, rake de US$ 1,00 e jackpot de US$ 0,10.
        #expect(nl10.fees(pot: 2010) == 110)
        // Abaixo do teto e do pote mínimo do jackpot.
        #expect(nl10.fees(pot: 200) == 10)
        #expect(GGRake(bigBlind: Cents(25), players: 5).cap == 200)
        #expect(GGRake(bigBlind: Cents(10), players: 4).cap == 75)
    }

    @Test func gravidadePeloCustoEmBB() {
        #expect(HandAnalysis.Severity(evLossBB: 2.1) == .minor)
        #expect(HandAnalysis.Severity(evLossBB: 3) == .moderate)
        #expect(HandAnalysis.Severity(evLossBB: 10) == .moderate)
        #expect(HandAnalysis.Severity(evLossBB: 10.5) == .severe)
    }

    /// O selo da nota acompanha o erro que o app calculou, e nome interno do JSON não chega ao texto.
    @Test func respostaDoCoachSegueOApp() throws {
        let hand = try #require(Fixtures.parser.parse(Self.ajHand).hands.first)
        let analysis = HandAnalysis(hand: hand, precision: SolverPrecision(flopBudget: 25_000, maxIterations: 100, target: 0.005))
        let export = CoachExport(snapshot: .empty, sessions: 1, period: "Hoje", start: .distantPast, end: .distantPast,
                                 keyHands: [hand], analyses: [hand.handID: analysis])
        let advice = CoachAdvice(summary: "Seu luckBB foi -3.", sampleWarning: "", resultVsLuck: "", leaks: [], strengths: [],
                                 handNotes: [.init(handID: hand.handID, verdict: "cooler", note: "n"), .init(handID: "X", verdict: "good", note: "n")],
                                 nextSessionPlan: ["p"])
        let aligned = advice.aligned(with: export, language: .portuguese)
        #expect(aligned.handNotes.map(\.verdict) == ["cooler", "good"])
        // A mesma mão com um erro pré-flop da gravidade dada.
        func key(severity: String) throws -> CoachExport.KeyHand {
            let key = try #require(export.keyHands.first)
            var object = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(key)) as? [String: Any])
            var decisions = try #require(object["decisions"] as? [[String: Any]])
            decisions[1]["verdict"] = "mistake"
            decisions[1]["severity"] = severity
            object["decisions"] = decisions
            return try JSONDecoder().decode(CoachExport.KeyHand.self, from: JSONSerialization.data(withJSONObject: object))
        }
        // Erro leve: cooler continua cooler, mas a mão não pode ser "good". Com um erro médio, o selo é sempre "mistake".
        let minor = try key(severity: "minor")
        #expect(minor.label(for: "cooler") == "cooler" && minor.label(for: "good") == "mistake" && minor.label(for: "mistake") == "mistake")
        #expect(try key(severity: "moderate").label(for: "cooler") == "mistake")
        #expect(aligned.summary == "Seu saldo de sorte foi -3.")
        #expect(advice.aligned(with: export, language: .english).summary.contains("all-in luck"))
    }

    @Test func posicaoEmPoteMultiway() throws {
        let hands = CoachTests.hands.filter { CoachExport.postflopPosition($0) != nil }
        #expect(Set(hands.compactMap(CoachExport.postflopPosition)) == ["ip", "oop", "middle"])
        // O botão que viu o flop sempre age por último.
        #expect(hands.filter { $0.heroPosition == .btn }.allSatisfy { CoachExport.postflopPosition($0) == "ip" })
    }

    /// Multiway também usa a aposta efetiva: um all-in de 100 bb contra 20 bb do Hero custa 20 bb.
    @Test func precoMultiwayPelaApostaEfetiva() throws {
        let text = Self.ajHand
            .replacingOccurrences(of: "Seat 1: Hero ($10 in chips)", with: "Seat 1: Hero ($4 in chips)")
            .replacingOccurrences(of: "aaaa0006: folds", with: "aaaa0006: calls $0.63")
            .replacingOccurrences(of: "aaaa0005: bets $0.52\nHero: raises $0.87 to $1.39\naaaa0005: calls $0.87", with: "aaaa0005: bets $12.71 and is all-in\naaaa0006: folds\nHero: calls $3.27 and is all-in")
        let start = try #require(text.range(of: "*** TURN ***")), end = try #require(text.range(of: "Uncalled bet"))
        let short = text.replacingCharacters(in: start.lowerBound..<end.lowerBound, with: "")
        #expect(short != text && short.contains("bets $12.71"))
        let hand = try #require(Fixtures.parser.parse(short).hands.first)
        let call = try #require(HandAnalysis(hand: hand, precision: .fast).decisions(on: .flop).first)
        #expect(call.toCall == Cents(327))
        // Pote de 2,19 + 3,27 da aposta efetiva.
        #expect(call.potBefore == Cents(546))
    }

    @Test func vereditoPeloEVPerdido() {
        #expect(HandAnalysis.verdict(evLoss: 0.05, potFraction: 0.05).0 == .good)
        #expect(HandAnalysis.verdict(evLoss: 0.5, potFraction: 0.01).0 == .good)
        #expect(HandAnalysis.verdict(evLoss: 0.8, potFraction: 0.04).0 == .fine)
        #expect(HandAnalysis.verdict(evLoss: 2, potFraction: 0.1).0 == .questionable)
        #expect(HandAnalysis.verdict(evLoss: 5, potFraction: 0.3).0 == .mistake)
    }
}
