import Testing
@testable import PokerCore

@Suite("Equity")
struct EquityTests {
    static func cards(_ text: String) -> [Card] { text.split(separator: " ").compactMap { Card($0) } }

    @Test(arguments: [
        ("As Ks Qs Js Ts 2d 3c", HandEvaluator.Category.straightFlush),
        ("5h 4h 3h 2h Ah Kd Kc", .straightFlush),
        ("9c 9d 9h 9s Ad 2c 3c", .quads),
        ("Kc Kd Kh 7s 7d 2c 3c", .fullHouse),
        ("Kc Kd Kh 7s 7d 7c 3c", .fullHouse),
        ("2c 8c Jc Qc 4c Ad Ah", .flush),
        ("5d 4c 3h 2s Ad Kd Qc", .straight),
        ("Tc Jd Qh Ks Ad 2c 2d", .straight),
        ("7c 7d 7h As Kd 2c 4h", .trips),
        ("7c 7d 5h 5s Kd Kc 4h", .twoPair),
        ("7c 7d 5h 3s Kd Jc 4h", .pair),
        ("7c 9d 5h 3s Kd Jc 2h", .highCard),
    ])
    func categorias(hand: String, expected: HandEvaluator.Category) {
        #expect(HandEvaluator.category(of: HandEvaluator.evaluate(Self.cards(hand))) == expected)
    }

    @Test func desempates() {
        func v(_ s: String) -> UInt32 { HandEvaluator.evaluate(Self.cards(s)) }
        #expect(v("Ac Kd 7h 7s 2d 3c 9h") > v("Qc Kd 7h 7s 2d 3c 9h")) // kicker
        #expect(v("6c 2d 5h 4s 3d Kc Qh") > v("Ac 2d 5h 4s 3d Kc Qh")) // 6-high > roda
        #expect(v("Kc Kd 7h 7s 2d 2c Ah") == v("Kh Ks 7c 7d 2h 2s Ad")) // empate exato
        #expect(v("Kc Kd 7h 7s 2d 2c 3h") < v("Kh Ks 7c 7d 2h 2s 4d")) // kicker na 2 pares
        #expect(v("Ah Kh 9h 5h 2h Qc Jc") > v("Ah Kh 8h 7h 6h Qc Jc")) // flush 5a carta
    }

    @Test func equitiesConhecidas() {
        let calc = EquityCalculator()
        // AA vs KK pré-flop ≈ 81.9% / 18.1% (Monte Carlo 20k, semente fixa).
        let aaKK = calc.equities(hands: [Self.cards("As Ah"), Self.cards("Ks Kh")])
        #expect(abs(aaKK[0] - 0.819) < 0.012)
        #expect(abs(aaKK[0] + aaKK[1] - 1) < 1e-9)
        // Determinístico.
        #expect(calc.equities(hands: [Self.cards("As Ah"), Self.cards("Ks Kh")]) == aaKK)

        // Flop: exato. Set vs flush draw.
        let flop = calc.equities(hands: [Self.cards("8c 8d"), Self.cards("Ah Kh")], board: Self.cards("8h 5h 2c"))
        #expect(abs(flop[1] - 0.2525) < 0.01)

        // River completo: um vence.
        let river = calc.equities(hands: [Self.cards("As Ad"), Self.cards("Ks Kd")], board: Self.cards("2c 7h 9s Jd 3c"))
        #expect(river == [1, 0])

        // Split garantido (board joga).
        let chop = calc.equities(hands: [Self.cards("2c 3d"), Self.cards("2h 3s")], board: Self.cards("As Ks Qs Js Ts"))
        #expect(chop == [0.5, 0.5])
    }

    @Test func sidePotComContendersDiferentes() {
        let calc = EquityCalculator()
        // Turn: o short (0) só disputa o principal; 1 e 2 disputam o side.
        let hands = [Self.cards("As Ad"), Self.cards("Ks Kd"), Self.cards("Qs Qd")]
        let board = Self.cards("2c 7h 9s Jc")
        let shares = calc.layerShares(hands: hands, board: board, layers: [
            PotLayer(amount: Cents(300), contenders: [0, 1, 2]),
            PotLayer(amount: Cents(400), contenders: [1, 2]),
        ])
        #expect(abs(shares[0].reduce(0, +) - 1) < 1e-9)
        #expect(shares[1][0] == 0)
        #expect(shares[1][1] > 0.9)
        #expect(shares[0][0] > 0.9)
    }
}
