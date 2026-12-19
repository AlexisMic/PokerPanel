/// Gerador determinístico (SplitMix64): mesma mão, mesmo resultado em qualquer máquina.
public struct SplitMix64: RandomNumberGenerator, Sendable {
    private var state: UInt64
    public init(seed: UInt64) { state = seed }
    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Uma camada do pote (pote principal ou side pot) e quem disputa.
public struct PotLayer: Hashable, Sendable {
    public let amount: Cents
    /// Índices em `EquityCalculator.hands`.
    public let contenders: [Int]

    public init(amount: Cents, contenders: [Int]) {
        self.amount = amount
        self.contenders = contenders
    }
}

/// Equity por enumeração exata (até `exactLimit` boards) ou Monte Carlo com semente fixa.
public struct EquityCalculator: Sendable {
    public var exactLimit = 50_000
    public var samples = 20_000

    public init(exactLimit: Int = 50_000, samples: Int = 20_000) {
        self.exactLimit = exactLimit
        self.samples = samples
    }

    /// Fração esperada de cada camada para cada mão. `result[layer][player]`, somando 1 por camada
    /// entre os contenders.
    public func layerShares(hands: [[Card]], board: [Card], layers: [PotLayer], seed: UInt64 = 0x5EED) -> [[Double]] {
        precondition(board.count <= 5 && hands.allSatisfy { $0.count == 2 })
        let used = Set((hands.flatMap { $0 } + board).map(HandEvaluator.code))
        let deck = (0..<52).map(HandEvaluator.Code.init).filter { !used.contains($0) }
        let missing = 5 - board.count

        var base = [(UInt16, UInt16, UInt16, UInt16)](repeating: (0, 0, 0, 0), count: hands.count)
        for (i, hand) in hands.enumerated() {
            for card in hand + board { HandEvaluator.add(HandEvaluator.code(card), to: &base[i]) }
        }

        var totals = layers.map { _ in [Double](repeating: 0, count: hands.count) }
        var runs = 0.0
        var values = [UInt32](repeating: 0, count: hands.count)

        func score(_ extra: [HandEvaluator.Code]) {
            for i in hands.indices {
                var suits = base[i]
                for code in extra { HandEvaluator.add(code, to: &suits) }
                values[i] = HandEvaluator.evaluate(suits: suits)
            }
            for (l, layer) in layers.enumerated() {
                var best: UInt32 = 0
                var winners = 0
                for i in layer.contenders {
                    if values[i] > best { best = values[i]; winners = 1 } else if values[i] == best { winners += 1 }
                }
                let share = 1.0 / Double(winners)
                for i in layer.contenders where values[i] == best { totals[l][i] += share }
            }
            runs += 1
        }

        if missing == 0 {
            score([])
        } else if combinations(deck.count, missing) <= exactLimit {
            var pick = [HandEvaluator.Code](repeating: 0, count: missing)
            func recurse(_ start: Int, _ depth: Int) {
                if depth == missing { score(pick); return }
                var i = start
                while i <= deck.count - (missing - depth) {
                    pick[depth] = deck[i]
                    recurse(i + 1, depth + 1)
                    i += 1
                }
            }
            recurse(0, 0)
        } else {
            var rng = SplitMix64(seed: seed)
            var shuffled = deck
            var pick = [HandEvaluator.Code](repeating: 0, count: missing)
            for _ in 0..<samples {
                // Fisher-Yates parcial: só as primeiras `missing` posições.
                for j in 0..<missing {
                    let k = j + Int(rng.next() % UInt64(shuffled.count - j))
                    shuffled.swapAt(j, k)
                    pick[j] = shuffled[j]
                }
                score(pick)
            }
        }
        return totals.map { $0.map { $0 / runs } }
    }

    /// Equity simples num pote único com todos disputando.
    public func equities(hands: [[Card]], board: [Card] = []) -> [Double] {
        layerShares(hands: hands, board: board, layers: [PotLayer(amount: Cents(1), contenders: Array(hands.indices))])[0]
    }

    private func combinations(_ n: Int, _ k: Int) -> Int {
        guard k <= n else { return 0 }
        var result = 1
        for i in 0..<k { result = result * (n - i) / (i + 1) }
        return result
    }
}
