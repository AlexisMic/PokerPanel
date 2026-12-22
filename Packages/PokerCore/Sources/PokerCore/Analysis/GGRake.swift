/// O que o GG tira do pote, medido em 44.872 mãos reais de NL10 e NL25 (2023 e 2026): 5% com teto de US$ 1 no NL10 e
/// US$ 2 no NL25 em mesa de 5 ou 6, mais 1 bb de jackpot em potes a partir de 30 bb.
///
/// É a mesma conta para o EV do solver e para o preço do call: os dois têm que falar do mesmo pote.
struct GGRake: Hashable, Sendable {
    static let rate = 0.05
    /// Teto do rake, valor do jackpot e pote mínimo do jackpot, em centavos.
    let cap: Double
    let jackpot: Double
    let jackpotFrom: Double

    /// Teto com 4 jogadores é 3/4; com 2 ou 3 a amostra é mínima e metade é a melhor estimativa.
    /// Fora de NL10 e NL25 vale a mesma proporção em bb.
    init(bigBlind: Cents, players: Int) {
        let bb = Double(bigBlind.value)
        cap = bb * (bigBlind.value <= 10 ? 10 : 8) * (players >= 5 ? 1 : players == 4 ? 0.75 : 0.5)
        jackpot = bb
        jackpotFrom = 30 * bb
    }

    init(hand: ParsedHand) {
        self.init(bigBlind: hand.bigBlind, players: hand.seats.count { $0.isDealtIn })
    }

    func fees(pot: Double) -> Double { min(pot * Self.rate, cap) + (pot >= jackpotFrom ? jackpot : 0) }
}
