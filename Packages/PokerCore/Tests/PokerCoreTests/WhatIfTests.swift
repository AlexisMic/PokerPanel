import Testing
@testable import PokerCore

/// Hipóteses do painel "E se?": outra mão do Hero e outro perfil dos oponentes.
@Suite("E se?")
struct WhatIfTests {
    private static let precision = SolverPrecision(flopBudget: 25_000, maxIterations: 100, target: 0.005)

    private func cards(_ text: String) -> [Card] { text.split(separator: " ").map { Card($0)! } }

    private func ajHand() throws -> ParsedHand {
        try #require(Fixtures.parser.parse(PostflopReadTests.ajHand).hands.first)
    }

    private func weight(_ range: ComboRange, _ name: String) -> Double {
        range.combos.filter { HoleCardClass(cards: $0.cards)?.description == name }.reduce(0) { $0 + $1.weight }
    }

    // MARK: Ranges

    @Test func ordemDasMaos() {
        let order = HoleCardClass.byStrength.map(\.description)
        #expect(order.count == 169 && Set(order).count == 169)
        #expect(order.prefix(3) == ["AA", "KK", "QQ"])
        func isBetter(_ a: String, _ b: String) -> Bool { order.firstIndex(of: a)! < order.firstIndex(of: b)! }
        #expect(isBetter("AQs", "AQo") && isBetter("AKo", "AJo") && isBetter("T9s", "T9o") && isBetter("KQo", "72o"))
    }

    @Test(arguments: Position.allCases)
    func perfilMudaALargura(position: Position) throws {
        guard let reference = PreflopRanges.rfi(position) else { return }
        let range = ComboRange(reference)
        #expect(range.adjusted(to: .standard) == range)
        let tight = range.adjusted(to: .tight), loose = range.adjusted(to: .loose)
        #expect(abs(tight.totalWeight - range.totalWeight * 0.6) < 0.01)
        #expect(abs(loose.totalWeight - range.totalWeight * 1.6) < 0.01)
        for combo in loose.combos + tight.combos { #expect(combo.weight > 0 && combo.weight <= 1) }
        // Tight só perde mãos, loose só ganha.
        for holeClass in HoleCardClass.all.map(\.description) {
            #expect(weight(tight, holeClass) <= weight(range, holeClass) + 1e-9)
            #expect(weight(loose, holeClass) >= weight(range, holeClass) - 1e-9)
        }
        #expect(weight(tight, "AA") == 6)
    }

    @Test func quemPagaLooseNaoGanhaAsMaosDe3bet() throws {
        let ranges = try #require(PreflopRanges.vsOpen(hero: .bb, opener: .co))
        let loose = ComboRange(ranges.call).adjusted(to: .loose, raising: ranges.threeBet.core)
        #expect(weight(loose, "AA") == 0 && weight(loose, "AKo") == 0)
        #expect(loose.totalWeight > ComboRange(ranges.call).totalWeight * 1.5)
    }

    // MARK: Quem tem perfil

    @Test func oponentesQueEntramNasDecisoes() throws {
        #expect(try ajHand().opponentsFacingHero == ["aaaa0005"])
        for hand in HandFactsTests.hands.values {
            let opponents = hand.opponentsFacingHero
            #expect(!opponents.contains(ParsedHand.heroName) && Set(opponents).count == opponents.count)
            // Toda decisão com equity contra ranges tem alguém para receber o perfil.
            let analysis = HandAnalysis(hand: hand, samples: 50, precision: .fast)
            #expect(analysis.decisions.contains { $0.equityVsRange != nil } == !opponents.isEmpty, "\(hand.handID)")
        }
    }

    // MARK: Análise

    @Test func semMudancaEhAAnaliseOficial() throws {
        let hand = try ajHand()
        #expect(!WhatIf().changes(hand))
        #expect(!WhatIf(heroCards: hand.heroCards.reversed(), villainStyles: ["aaaa0005": .standard]).changes(hand))
        #expect(WhatIf(heroCards: cards("Ah Qh")).changes(hand))
        #expect(WhatIf(villainStyles: ["aaaa0005": .loose]).changes(hand))
        #expect(HandAnalysis(hand: hand, whatIf: WhatIf(), precision: .fast) == HandAnalysis(hand: hand, precision: .fast))
    }

    @Test func trocarAMaoMudaOVereditoEMantemALinha() throws {
        let hand = try ajHand()
        let official = HandAnalysis(hand: hand, precision: .fast)
        let suited = HandAnalysis(hand: hand, whatIf: WhatIf(heroCards: cards("As Js")), precision: .fast)
        #expect(suited.decisions.map(\.action) == official.decisions.map(\.action))
        // AJo não paga o 3bet do SB; AJs está no range de pagar.
        #expect(official.decisions[1].verdict == .mistake)
        #expect(suited.decisions[1].verdict == .good && suited.decisions[1].reason == .inRange)
        #expect(suited.decisions.dropFirst(2).allSatisfy { $0.gto != nil })
        // Sem par: a força da mão também é a da hipótese.
        let bluff = HandAnalysis(hand: hand, whatIf: WhatIf(heroCards: cards("9s 8s")), precision: .fast)
        #expect(bluff.decisions(on: .flop).first?.strength?.made == .nothing)
        #expect(hand.cardsUnavailableToHero == Set(cards("Jc Ac 5d Qh 5h")))
    }

    @Test func perfilMexeNaEquityENoPreco() throws {
        let hand = try ajHand()
        func analysis(_ style: VillainStyle) -> HandAnalysis {
            HandAnalysis(hand: hand, whatIf: WhatIf(villainStyles: ["aaaa0005": style]), precision: Self.precision)
        }
        let tight = analysis(.tight), standard = analysis(.standard), loose = analysis(.loose)
        // Call de AJo contra 3bet: quanto mais largo o range do 3bet, menos custa.
        let equities = try [tight, standard, loose].map { try #require($0.decisions[1].equityVsRange) }
        #expect(equities[0] < equities[1] && equities[1] < equities[2])
        let losses = try [tight, standard, loose].map { try #require($0.decisions[1].evLossBB) }
        #expect(losses[0] > losses[1] && losses[1] > losses[2])
        // No river, o SB tight quase nunca daria o shove no equilíbrio: a leitura avisa. O range oficial tem um shove de verdade.
        let river = try [tight, standard].map { try #require($0.decisions(on: .river).first?.gto) }
        #expect(river[0].isVillainPlayRare && !river[1].isVillainPlayRare)
        #expect(try (0...1).contains(#require(river[1].villainFrequency)))
        // O open do Hero não depende de ninguém.
        #expect(tight.decisions[0] == standard.decisions[0] && loose.decisions[0] == standard.decisions[0])
        // Depois do flop o solver recebe o range do perfil.
        for result in [tight, loose] {
            #expect(result.decisions(on: .flop).first?.gto != nil)
            #expect(result.decisions(on: .flop).first?.equityVsRange != standard.decisions(on: .flop).first?.equityVsRange)
        }
    }

    @Test func perfilValeEmPoteMultiway() throws {
        let hand = try #require(HandFactsTests.hands["HD3189620823"])
        let opponents = hand.opponentsFacingHero
        #expect(opponents.count == 2)
        let loose = WhatIf(villainStyles: Dictionary(uniqueKeysWithValues: opponents.map { ($0, .loose) }))
        let before = HandAnalysis(hand: hand).decisions(on: .flop), after = HandAnalysis(hand: hand, whatIf: loose).decisions(on: .flop)
        #expect(before.first?.equityVsRange != after.first?.equityVsRange)
    }
}
