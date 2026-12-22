/// Preço de um call pré-flop contra raise fora dos ranges de referência (enfrentando 3bet, squeeze...).
///
/// Equity crua não basta: quem paga o 3bet não leva a equity inteira até o showdown. A realização vem da média do
/// solver em 100 flops de pote 3betado (`ggtool solver-calibration realization`), arredondada.
enum PreflopPrice {
    static func realization(_ hand: HoleCardClass, inPosition: Bool) -> Double {
        if hand.isPair { return inPosition ? 0.85 : 0.7 }
        if hand.suited { return inPosition ? 0.8 : 0.6 }
        return inPosition ? 0.6 : 0.35
    }

    /// Folga em bb: a realização é média por tipo de mão, com erro de ~0,5 bb num pote 3betado.
    static let fineLoss = 0.75
    static let questionableLoss = 2.0
}
