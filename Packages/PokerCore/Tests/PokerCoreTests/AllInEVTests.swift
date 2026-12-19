import Foundation
import Testing
@testable import PokerCore

@Suite("All-in EV")
struct AllInEVTests {
    static let edgeFiles = [
        "sidepot-hero-wins-main-and-side", "ev-cashout-loser-receives", "run-it-three-times", "run-it-twice-hero",
        "two-allins-three-players", "ev-cashout-hero-receives-chop", "ev-cashout-hero-pays-risk-2023",
        "sidepot-3-allins-hero-loses-2023", "missed-blind", "straddle-2023", "time-bank-card", "legacy-2023-format",
    ]

    static func hands(_ name: String) throws -> [ParsedHand] {
        Fixtures.parser.parse(try Fixtures.text("edge-cases/\(name).txt")).hands
    }

    static var allHands: [ParsedHand] {
        let sessions = HandFactsTests.hands.values
        let edges = edgeFiles.flatMap { (try? hands($0)) ?? [] }
        return Array(sessions) + edges
    }

    @Test func camadasSomamOPoteTotal() {
        var checked = 0
        for hand in Self.allHands {
            let folded = Set(hand.streets.flatMap(\.actions).filter { $0.kind == .fold }.map(\.player))
            let live = hand.seats.filter { $0.isDealtIn && !folded.contains($0.player) }.map(\.player)
            guard live.count >= 2 else { continue }
            let layers = AllInEV.layers(invested: hand.invested, live: live)
            #expect(layers.map(\.amount).sum() == hand.pot.total, "\(hand.handID)")
            checked += 1
        }
        #expect(checked >= 20)
    }

    /// Soma dos EVs de todos os jogadores = −taxas do pote (+ time bank): EV é soma zero menos o rake.
    @Test func evDeTodosFechaComAsTaxas() throws {
        var checked = 0
        for hand in Self.allHands {
            let folded = Set(hand.streets.flatMap(\.actions).filter { $0.kind == .fold }.map(\.player))
            // Qualquer jogador vivo serve de referência (muitos all-ins do arquivo são entre vilões).
            guard let reference = hand.seats.first(where: { $0.isDealtIn && !folded.contains($0.player) }),
                  let heroEV = AllInEV.compute(for: hand, hero: reference.player) else { continue }
            var total = Int64(0)
            for seat in hand.seats where seat.isDealtIn {
                if folded.contains(seat.player) || hand.invested[seat.player] == nil {
                    total -= hand.invested[seat.player]?.value ?? 0
                    continue
                }
                let ev = try #require(AllInEV.compute(for: hand, hero: seat.player), "\(hand.handID) \(seat.player)")
                total += (ev.evNet - (hand.timeBank[seat.player] ?? .zero)).value
            }
            // Arredondamento de 1 centavo por jogador.
            #expect(abs(total + hand.pot.totalFees.value) <= Int64(hand.tableSize), "\(hand.handID)")
            #expect((0...1).contains(heroEV.heroEquity))
            checked += 1
        }
        #expect(checked >= 5)
    }

    @Test func maoSemAllInNaoTemEV() throws {
        // CO fold pré-flop.
        #expect(AllInEV.compute(for: try #require(HandFactsTests.hands["HD3163524321"])) == nil)
    }

    @Test func runItTwiceUsaOBoardAteOAllIn() throws {
        for hand in try Self.hands("run-it-twice-hero") {
            guard let ev = AllInEV.compute(for: hand) else { continue }
            #expect(ev.street < .river)
            #expect(hand.runCount >= 2)
        }
    }

    @Test func listaParaConferencia() {
        for hand in Self.allHands {
            guard let ev = AllInEV.compute(for: hand) else { continue }
            print("AIEV", hand.handID, ev.street, String(format: "%.3f", ev.heroEquity), ev.opponents, ev.evNet, ev.actualNet)
        }
    }
}

