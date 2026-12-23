/// Hipótese do usuário sobre uma mão jogada: outras cartas para o Hero, outro perfil para os oponentes, ou os dois.
/// A linha de apostas continua a que aconteceu.
public struct WhatIf: Hashable, Sendable {
    /// `nil` mantém as cartas reais.
    public var heroCards: [Card]?
    /// Perfil por jogador; quem não está aqui é `standard`.
    public var villainStyles: [String: VillainStyle]

    public init(heroCards: [Card]? = nil, villainStyles: [String: VillainStyle] = [:]) {
        self.heroCards = heroCards
        self.villainStyles = villainStyles
    }

    /// Se muda alguma coisa em relação à análise padrão da mão.
    public func changes(_ hand: ParsedHand) -> Bool {
        (heroCards.map { Set($0) != Set(hand.heroCards) } ?? false) || villainStyles.values.contains { $0 != .standard }
    }
}

extension HandAnalysis {
    /// A mesma mão analisada com a hipótese no lugar do que se sabe dela.
    public init(hand: ParsedHand, whatIf: WhatIf, samples: Int = 10_000, precision: SolverPrecision = .standard) {
        var changed = hand
        if let cards = whatIf.heroCards { changed.heroCards = cards }
        self.init(hand: changed, samples: samples, precision: precision, villainStyles: whatIf.villainStyles)
    }
}

extension ParsedHand {
    /// Oponentes cujo range entra em alguma decisão do Hero, na ordem de ação do pré-flop. São os que têm perfil.
    public var opponentsFacingHero: [String] {
        let hero = Self.heroName
        var result = Set<String>(), folded = Set<String>(), entered = Set<String>()
        var raised = false
        for action in actions(on: .preflop) {
            if action.player == hero, raised { result.formUnion(entered.subtracting(folded)) }
            if action.kind == .fold { folded.insert(action.player) }
            if action.isVoluntary { entered.insert(action.player) }
            if action.kind == .raise { raised = true }
        }
        for street in streets.sorted(by: { $0.street < $1.street }) where street.street > .preflop {
            if street.actions.contains(where: { $0.player == hero }) {
                result.formUnion(seats.filter { $0.isDealtIn && !folded.contains($0.player) }.map(\.player))
            }
            folded.formUnion(street.actions.filter { $0.kind == .fold }.map(\.player))
        }
        result.remove(hero)
        return seats.filter { result.contains($0.player) }
            .sorted { ($0.position?.seatOrder ?? 9, $0.seat) < ($1.position?.seatOrder ?? 9, $1.seat) }
            .map(\.player)
    }

    /// Cartas que o Hero não pode ter numa hipótese: as do board.
    public var cardsUnavailableToHero: Set<Card> { Set(boards.flatMap(\.self)) }
}
