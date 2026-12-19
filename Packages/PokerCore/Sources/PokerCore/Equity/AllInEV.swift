/// Resultado esperado do Hero numa mão que foi all-in antes do river com showdown.
///
/// EV = Σ (fração esperada do Hero em cada camada do pote × camada × (1 − taxa do pote))
///      − investido + time bank.
/// Cashout do GG fica fora: é um seguro pago à parte e o EV já é o valor "justo" da mão.
public struct AllInEV: Hashable, Sendable, Codable {
    /// Street em que a ação terminou (o resto do board saiu sem ação).
    public let street: Street
    /// Equity do Hero no pote principal no momento do all-in.
    public let heroEquity: Double
    public let evNet: Cents
    public let actualNet: Cents
    public let opponents: Int

    /// Sorte da mão: real − esperado.
    public var luck: Cents { actualNet - evNet }

    public static func compute(for hand: ParsedHand, hero: String = ParsedHand.heroName,
                               calculator: EquityCalculator = EquityCalculator()) -> AllInEV? {
        guard let heroSeat = hand.seats.first(where: { $0.player == hero && $0.isDealtIn }),
              hand.heroCards.count == 2 || hero != ParsedHand.heroName
        else { return nil }

        let folded = Set(hand.streets.flatMap(\.actions).filter { $0.kind == .fold }.map(\.player))
        let live = hand.seats.filter { $0.isDealtIn && !folded.contains($0.player) }.map(\.player)
        guard live.count >= 2, live.contains(heroSeat.player) else { return nil }

        // Street da última ação; sem ação nenhuma (todos all-in nos blinds) conta como pré-flop.
        let lastStreet = hand.streets.filter { !$0.actions.isEmpty }.map(\.street).max() ?? .preflop
        let known = [0, 3, 4, 5][lastStreet.rawValue]
        guard let board = hand.boards.first, board.count == 5, known < 5 else { return nil }

        var holeCards: [[Card]] = []
        for player in live {
            let cards = player == ParsedHand.heroName ? hand.heroCards : (hand.shownCards[player] ?? [])
            guard cards.count == 2 else { return nil }
            holeCards.append(cards)
        }
        guard let heroIndex = live.firstIndex(of: hero) else { return nil }

        let layers = Self.layers(invested: hand.invested, live: live)
        guard !layers.isEmpty else { return nil }
        let shares = calculator.layerShares(hands: holeCards, board: Array(board.prefix(known)), layers: layers,
                                            seed: Self.seed(hand.handID))

        let total = Double(hand.pot.total.value)
        let factor = total > 0 ? Double((hand.pot.total - hand.pot.totalFees).value) / total : 1
        var expected = 0.0
        for (index, layer) in layers.enumerated() {
            expected += shares[index][heroIndex] * Double(layer.amount.value) * factor
        }
        let invested = hand.invested[hero] ?? .zero
        let timeBank = hand.timeBank[hero] ?? .zero
        let evNet = Cents(Int64(expected.rounded())) - invested + timeBank

        return AllInEV(street: lastStreet, heroEquity: shares[0][heroIndex], evNet: evNet,
                       actualNet: hand.net(for: hero), opponents: live.count - 1)
    }

    /// Camadas a partir do investido de cada um. Dinheiro de quem foldou entra nas camadas até o
    /// valor que essa pessoa colocou.
    static func layers(invested: [String: Cents], live: [String]) -> [PotLayer] {
        let levels = Array(Set(live.map { invested[$0]?.value ?? 0 })).filter { $0 > 0 }.sorted()
        var result: [PotLayer] = []
        var previous: Int64 = 0
        for level in levels {
            var amount: Int64 = 0
            for value in invested.values.map(\.value) {
                amount += min(value, level) - min(value, previous)
            }
            let contenders = live.indices.filter { (invested[live[$0]]?.value ?? 0) >= level }
            result.append(PotLayer(amount: Cents(amount), contenders: contenders))
            previous = level
        }
        // Sobra de quem foldou acima do maior nível vivo (raro): vai para a última camada.
        let leftover = invested.values.map(\.value).reduce(0) { $0 + max($1 - previous, 0) }
        if leftover > 0, let last = result.popLast() {
            result.append(PotLayer(amount: last.amount + Cents(leftover), contenders: last.contenders))
        }
        return result
    }

    /// FNV-1a do hand ID: semente estável por mão.
    static func seed(_ handID: String) -> UInt64 {
        handID.utf8.reduce(0xcbf2_9ce4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }
    }
}
