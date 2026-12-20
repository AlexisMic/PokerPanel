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
            if let showdown = replay.steps.first(where: { $0.isShowdown }) {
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
        #expect(replay.steps.first?.event == .blinds)
        #expect(replay.steps.contains { if case let .street(.flop, cards) = $0.event { cards.count == 3 && $0.boards[0].count == 3 } else { false } })
        #expect(replay.steps.contains { $0.isShowdown })
        let hero = try #require(replay.steps[0].players.first { $0.isHero })
        #expect(hero.cards.count == 2)
    }

    @Test func runItTwiceMostraOsDoisBoards() throws {
        let hand = try #require(AllInEVTests.hands("run-it-twice-hero").first { $0.runCount == 2 })
        let replay = HandReplay(hand: hand)
        let showdown = try #require(replay.steps.first { $0.isShowdown })
        #expect(showdown.boards.count == 2)
        #expect(showdown.event == .showdown(boards: 2))
    }
}

@Test("O último passo é o pagamento, com o maior ganhador primeiro")
func pagamentoNoFim() throws {
    for hand in HandReplayTests.hands.prefix(200) {
        let last = try #require(HandReplay(hand: hand).steps.last)
        guard case let .payout(payouts, fees) = last.event else {
            Issue.record("\(hand.handID): último passo não é pagamento")
            continue
        }
        #expect(payouts.map(\.amount) == payouts.map(\.amount).sorted(by: >))
        #expect(fees == hand.pot.totalFees)
    }
}

private extension HandReplay.Step {
    var isShowdown: Bool {
        if case .showdown = event { true } else { false }
    }
}
