import Testing
@testable import PokerCore

@Suite("Replayer")
struct HandReplayTests {
    static var hands: [ParsedHand] { AllInEVTests.allHands }

    /// No fim, stack de cada um = inicial − investido + coletado; o pote antes do pagamento = Total pot.
    @Test func stacksFinaisFecham() throws {
        var showdowns = 0
        for hand in Self.hands {
            let replay = HandReplay(hand: hand)
            let last = try #require(replay.steps.last)
            for player in last.players {
                let expected = (hand.seats.first { $0.player == player.name }?.startingStack ?? .zero)
                    - (hand.invested[player.name] ?? .zero) + (hand.collected[player.name] ?? .zero)
                #expect(player.stack == expected, "\(hand.handID) \(player.name)")
                #expect(player.committed == .zero)
            }
            // No showdown o uncalled já voltou: o pote é o Total pot do resumo.
            if let showdown = replay.steps.first(where: { $0.title.hasPrefix("Showdown") }) {
                #expect(showdown.pot == hand.pot.total, "\(hand.handID)")
                showdowns += 1
            }
            #expect(replay.steps.map(\.index) == Array(replay.steps.indices))
        }
        #expect(showdowns >= 20)
    }

    @Test func passosDeUmaMaoSimples() throws {
        // BTN abre e ganha no showdown.
        let replay = HandReplay(hand: try #require(HandFactsTests.hands["HD3163432958"]))
        #expect(replay.steps.first?.title == "Blinds")
        #expect(replay.steps.contains { $0.title.hasPrefix("Flop ") && $0.boards[0].count == 3 })
        #expect(replay.steps.contains { $0.title.hasPrefix("Showdown") })
        let hero = try #require(replay.steps[0].players.first { $0.isHero })
        #expect(hero.cards.count == 2)
    }

    @Test func runItTwiceMostraOsDoisBoards() throws {
        let hand = try #require(AllInEVTests.hands("run-it-twice-hero").first { $0.runCount == 2 })
        let replay = HandReplay(hand: hand)
        let showdown = try #require(replay.steps.first { $0.title.hasPrefix("Showdown") })
        #expect(showdown.boards.count == 2)
    }
}
