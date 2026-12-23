/// Combo de duas cartas (códigos 0...51) com o peso dele no range.
public struct SolverCombo: Hashable, Sendable {
    public let a: UInt8
    public let b: UInt8
    public var weight: Float

    public init(_ a: UInt8, _ b: UInt8, weight: Float = 1) {
        self.a = a
        self.b = b
        self.weight = weight
    }

    var mask: UInt64 { 1 << UInt64(a) | 1 << UInt64(b) }
}

/// Ação na árvore. `bet` leva o total que o jogador terá colocado na street (vale para aposta e raise).
public enum SolverAction: Hashable, Sendable {
    case fold, check, call
    case bet(to: Double)
}

/// Um spot heads-up a partir do começo de uma street. Jogador 0 = fora de posição (age primeiro).
public struct PostflopSpot: Hashable, Sendable {
    public var board: [UInt8]
    public var pot: Double
    /// Stack efetivo de cada um no começo da street.
    public var stack: Double
    public var ranges: [[SolverCombo]]
    /// Ações que aconteceram na street: a árvore inclui os tamanhos reais nesse caminho.
    public var line: [SolverAction]
    /// Tamanhos oferecidos fora da linha real, em fração do pote.
    public var betSizes: [Double]
    /// Tamanhos comparados com o real onde quem está em `focus` apostou ou aumentou: é ali que o tamanho é julgado, e
    /// a grade é mais fina. `nil` = os mesmos de `betSizes` e `raiseSize`.
    public var judgedBetSizes: [Double]?
    public var judgedRaiseSizes: [Double]?
    /// Quem está sendo analisado. Na linha real, o outro jogador só tem um tamanho além do que usou, o que
    /// encolhe a árvore sem mudar as opções de quem interessa. `nil` = os dois completos.
    public var focus: Int?
    /// Raise fora da linha real, em fração do pote depois do call.
    public var raiseSize: Double
    public var rakeRate: Double
    public var rakeCap: Double
    /// Valor fixo tirado de potes a partir de `jackpotFrom` (jackpot do GG).
    public var jackpot: Double
    public var jackpotFrom: Double
    /// Rivers amostrados por turn quando a árvore começa no flop; `nil` = todos. Os turns entram sempre todos:
    /// amostrar turns dá peso errado aos outs e muda o EV em até ~6% do pote.
    public var riversPerTurn: Int?

    public init(board: [UInt8], pot: Double, stack: Double, ranges: [[SolverCombo]], line: [SolverAction] = [],
                betSizes: [Double] = [0.33, 0.75], raiseSize: Double = 0.75,
                judgedBetSizes: [Double]? = nil, judgedRaiseSizes: [Double]? = nil, rakeRate: Double = 0, rakeCap: Double = 0,
                jackpot: Double = 0, jackpotFrom: Double = .infinity,
                riversPerTurn: Int? = nil, focus: Int? = nil) {
        self.board = board
        self.pot = pot
        self.stack = stack
        self.ranges = ranges
        self.line = line
        self.betSizes = betSizes
        self.raiseSize = raiseSize
        self.judgedBetSizes = judgedBetSizes
        self.judgedRaiseSizes = judgedRaiseSizes
        self.rakeRate = rakeRate
        self.rakeCap = rakeCap
        self.jackpot = jackpot
        self.jackpotFrom = jackpotFrom
        self.riversPerTurn = riversPerTurn
        self.focus = focus
    }

    /// O que a casa tira de um pote desse tamanho.
    func fees(_ pot: Double) -> Double { min(pot * rakeRate, rakeCap) + (pot >= jackpotFrom ? jackpot : 0) }
}
