/// Tendências de um jogador que não segue o equilíbrio: quanto cada ação "vale a mais" para ele, em fração do pote.
/// Fold e check são o zero.
///
/// Apostas têm dois números, um para as mãos fracas e outro para as fortes, e as do meio ficam entre eles. É o que
/// separa um nit, que quase não blefa mas aposta as mãos boas, de quem só é passivo.
public struct StrategyBias: Hashable, Sendable {
    /// Tendência de apostar ou aumentar.
    public struct Aggression: Hashable, Sendable {
        /// Com uma mão que não leva nada do pote sem apostar.
        public var bluff: Double
        /// Com uma mão que leva o pote inteiro.
        public var value: Double

        public init(bluff: Double = 0, value: Double = 0) {
            self.bluff = bluff
            self.value = value
        }

        /// `share` = parte do pote que a mão leva sem apostar.
        func bonus(share: Float) -> Float {
            let share = min(max(share, 0), 1)
            return Float(bluff) * (1 - share) + Float(value) * share
        }
    }

    /// Apostar quando ninguém apostou.
    public var bet: Aggression
    /// Aumentar uma aposta.
    public var raise: Aggression
    /// Pagar uma aposta.
    public var call: Double

    public init(bet: Aggression = Aggression(), raise: Aggression = Aggression(), call: Double = 0) {
        self.bet = bet
        self.raise = raise
        self.call = call
    }

    /// Diferença de valor, em fração do pote, que multiplica por *e* a preferência por uma ação. Menor = quem desvia
    /// ainda evita as jogadas claramente ruins.
    static let temperature: Float = 0.1
    /// Quanto da estratégia de partida é uniforme: sem isso, uma ação que o equilíbrio nunca usa nunca apareceria.
    static let exploration: Float = 0.1
}
