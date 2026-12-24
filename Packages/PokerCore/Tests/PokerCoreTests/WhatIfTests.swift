import Foundation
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
        #expect(abs(range.scaled(by: 1).totalWeight - range.totalWeight) < 1e-6)
        let narrow = range.scaled(by: 0.6), wide = range.scaled(by: 1.6)
        #expect(abs(narrow.totalWeight - range.totalWeight * 0.6) < 0.01)
        #expect(abs(wide.totalWeight - range.totalWeight * 1.6) < 0.01)
        #expect(range.scaled(by: 9).totalWeight == 1326)
        for combo in wide.combos + narrow.combos { #expect(combo.weight > 0 && combo.weight <= 1) }
        // Mais estreito só perde mãos, mais largo só ganha.
        for holeClass in HoleCardClass.all.map(\.description) {
            #expect(weight(narrow, holeClass) <= weight(range, holeClass) + 1e-9)
            #expect(weight(wide, holeClass) >= weight(range, holeClass) - 1e-9)
        }
        #expect(weight(narrow, "AA") == 6)
        // Mais estreito perde da mais fraca para a mais forte: só uma classe fica pela metade.
        let kept = HoleCardClass.byStrength.map { (weight(narrow, $0.description), weight(range, $0.description)) }.filter { $0.1 > 0 }
        let firstCut = try #require(kept.firstIndex { $0.0 < $0.1 - 1e-9 })
        #expect(kept.dropFirst(firstCut + 1).allSatisfy { $0.0 == 0 })
    }

    /// Cada ação tem a sua largura: o fish paga muito mais e quase não dá 3bet, então paga com as mãos que não aumentou.
    @Test func cadaAcaoTemALarguraDela() throws {
        let ranges = try #require(PreflopRanges.vsOpen(hero: .bb, opener: .co))
        func call(_ style: VillainStyle) -> ComboRange {
            ComboRange(ranges.call).scaled(by: style.preflop.call, raising: (ComboRange(ranges.threeBet), style.preflop.threeBet))
        }
        func reraise(_ style: VillainStyle) -> ComboRange { ComboRange(ranges.threeBet).scaled(by: style.preflop.threeBet) }
        let reference = ComboRange(ranges.call).totalWeight
        #expect(call(.fish).totalWeight > reference * 2 && reraise(.fish).totalWeight < ComboRange(ranges.threeBet).totalWeight)
        #expect(weight(call(.fish), "AKo") > 0 && weight(call(.fish), "AA") == 0)
        #expect(weight(call(.maniac), "AKo") == 0 && weight(call(.maniac), "QQ") == 0)
        #expect(reraise(.maniac).totalWeight > reraise(.lag).totalWeight && reraise(.lag).totalWeight > reraise(.nit).totalWeight)
        #expect(call(.nit).totalWeight < reference)
        // Nenhuma mão é paga e aumentada mais de 100% das vezes.
        for style in VillainStyle.allCases where style != .gto {
            for holeClass in HoleCardClass.all {
                let name = holeClass.description
                #expect(weight(call(style), name) + weight(reraise(style), name) <= Double(holeClass.combos) + 1e-6, "\(style) \(name)")
            }
        }
    }

    // MARK: Perfis salvos

    @Test func perfisAntigosContinuamAbrindo() throws {
        let saved = Data(#"{"a":"tight","b":"standard","c":"loose","d":"maniac"}"#.utf8)
        let styles = try JSONDecoder().decode([String: VillainStyle].self, from: saved)
        #expect(styles == ["a": .nit, "b": .gto, "c": .lag, "d": .maniac])
        #expect(try JSONDecoder().decode([String: VillainStyle].self, from: JSONEncoder().encode(styles)) == styles)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode([VillainStyle].self, from: Data(#"["x"]"#.utf8)) }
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
        #expect(!WhatIf(heroCards: hand.heroCards.reversed(), villainStyles: ["aaaa0005": .gto]).changes(hand))
        #expect(WhatIf(heroCards: cards("Ah Qh")).changes(hand))
        #expect(WhatIf(villainStyles: ["aaaa0005": .maniac]).changes(hand))
        #expect(HandAnalysis(hand: hand, whatIf: WhatIf(), precision: .fast) == HandAnalysis(hand: hand, precision: .fast))
    }

    @Test func trocarAMaoMudaOVereditoEMantemALinha() throws {
        let hand = try ajHand()
        let official = HandAnalysis(hand: hand, precision: .fast)
        let suited = HandAnalysis(hand: hand, whatIf: WhatIf(heroCards: cards("As Js")), precision: .fast)
        #expect(suited.decisions.map(\.action) == official.decisions.map(\.action))
        // AJo fica perto do preço contra o 3bet do SB; AJs está no range de pagar.
        #expect(official.decisions[1].verdict == .fine && official.decisions[1].reason == .callCloseToOdds)
        #expect(suited.decisions[1].verdict == .good && suited.decisions[1].reason == .inRange)
        #expect(suited.decisions.dropFirst(2).allSatisfy { $0.gto != nil })
        // Sem par: a força da mão também é a da hipótese.
        let bluff = HandAnalysis(hand: hand, whatIf: WhatIf(heroCards: cards("9s 8s")), precision: .fast)
        #expect(bluff.decisions(on: .flop).first?.strength?.made == .nothing)
        #expect(hand.cardsUnavailableToHero == Set(cards("Jc Ac 5d Qh 5h")))
    }

    @Test func perfilMexeNosVereditos() throws {
        let hand = try ajHand()
        func analysis(_ style: VillainStyle) -> HandAnalysis {
            HandAnalysis(hand: hand, whatIf: WhatIf(villainStyles: ["aaaa0005": style]), precision: Self.precision)
        }
        let nit = analysis(.nit), gto = analysis(.gto), maniac = analysis(.maniac)
        // Call de AJo contra 3bet: quanto mais largo o range do 3bet, menos custa.
        let equities = try [nit, gto, maniac].map { try #require($0.decisions[1].equityVsRange) }
        #expect(equities[0] < equities[1] && equities[1] < equities[2])
        let losses = try [nit, gto, maniac].map { try #require($0.decisions[1].evLossBB) }
        #expect(losses[0] > losses[1] && losses[1] > losses[2])
        // O open do Hero não depende de ninguém.
        #expect(nit.decisions[0] == gto.decisions[0] && maniac.decisions[0] == gto.decisions[0])

        // River: o preço é o mesmo contra qualquer um; o que muda é quanto o oponente blefa.
        let rivers = try [nit, gto, maniac].map { try #require($0.decisions(on: .river).first) }
        let points = try rivers.map { try #require($0.turningPoint) }
        #expect(Set(points.map(\.needed)).count == 1)
        #expect(points[0].estimated < points[1].estimated && points[1].estimated < points[2].estimated)
        #expect(points[2].isCallProfitable && rivers[2].verdict == .good)
        #expect(!points[0].isCallProfitable && rivers[0].verdict == .mistake)
        // Só o river tem ponto de virada.
        #expect(maniac.decisions.filter { $0.street != .river }.allSatisfy { $0.turningPoint == nil })

        for (style, result) in [(VillainStyle.nit, nit), (.gto, gto), (.maniac, maniac)] {
            for decision in result.decisions where decision.street > .preflop {
                let read = try #require(decision.gto)
                #expect(read.villain == style)
                // Contra um perfil não há mistura: a melhor opção é a resposta.
                if style != .gto { #expect(read.best.frequency == 1 && read.options.reduce(0) { $0 + $1.frequency } == 1) }
            }
        }
    }

    /// AJs está no range de pagar o 3bet, então a referência não o condena contra o GTO; contra um nit, sim.
    @Test func referenciaPreflopCorrigidaPeloPerfil() throws {
        let hand = try ajHand()
        func call(_ text: String, _ style: VillainStyle) -> HandAnalysis.Decision {
            HandAnalysis(hand: hand, whatIf: WhatIf(heroCards: cards(text), villainStyles: ["aaaa0005": style]), precision: .fast).decisions[1]
        }
        #expect(call("As Js", .gto).reason == .inRange)
        let nit = call("As Js", .nit), maniac = call("As Js", .maniac)
        #expect(nit.reason == .versusProfile && maniac.reason == .versusProfile)
        #expect(nit.basis == .approximate)
        #expect(try #require(nit.evLossBB) > 0 && nit.verdict != .good)
        #expect(maniac.evLossBB == 0 && maniac.verdict == .good)
    }

    @Test func perfilValeEmPoteMultiway() throws {
        let hand = try #require(HandFactsTests.hands["HD3189620823"])
        let opponents = hand.opponentsFacingHero
        #expect(opponents.count == 2)
        let maniac = WhatIf(villainStyles: Dictionary(uniqueKeysWithValues: opponents.map { ($0, .maniac) }))
        let before = HandAnalysis(hand: hand).decisions(on: .flop), after = HandAnalysis(hand: hand, whatIf: maniac).decisions(on: .flop)
        #expect(before.first?.equityVsRange != after.first?.equityVsRange)
    }
}
