import PokerSolver

/// Quanto cálculo gastar no solver.
public struct SolverPrecision: Hashable, Sendable {
    /// Trabalho máximo no flop: limita quantos rivers entram na árvore por turn. Turn e river usam todas as cartas.
    public var flopBudget: Double
    public var maxIterations: Int
    /// Exploitability em que o solver para, em fração do pote (o dobro no flop).
    public var target: Double

    public init(flopBudget: Double, maxIterations: Int, target: Double) {
        self.flopBudget = flopBudget
        self.maxIterations = maxIterations
        self.target = target
    }

    public static let standard = SolverPrecision(flopBudget: 150_000, maxIterations: 200, target: 0.005)
    /// Para testes de estrutura que varrem muitas mãos: a estratégia não converge.
    static let fast = SolverPrecision(flopBudget: 6_000, maxIterations: 4, target: 1)

    /// Rivers por turn para um flop com esse total de combos.
    func riversPerTurn(combos: Int) -> Int { min(max(Int(flopBudget / Double(max(combos, 1) * 49)), 3), 8) }
}

/// Solução de equilíbrio para uma decisão do Hero, dados os ranges estimados dos dois.
public struct GTORead: Hashable, Sendable {
    public enum Choice: Hashable, Sendable {
        case fold, check, call
        /// Total colocado na street.
        case bet(to: Cents)
        case raise(to: Cents)
        case allIn
    }

    public struct Option: Hashable, Sendable {
        public let choice: Choice
        /// Frequência de equilíbrio com a mão do Hero.
        public let frequency: Double
        /// EV em bb em relação a foldar agora.
        public let ev: Double
    }

    public let options: [Option]
    /// Índice em `options` da ação que o Hero fez.
    public let takenIndex: Int
    /// Quanto a ação do Hero perde para a melhor opção, em bb e em fração do pote antes da ação.
    public let evLoss: Double
    public let evLossPotFraction: Double

    public var taken: Option { options[takenIndex] }
    public var best: Option { options.max { $0.ev < $1.ev }! }
}

/// O que se sabe numa decisão do Hero: range de cada oponente naquele momento e, heads-up, a solução do solver.
struct DecisionRead {
    let opponents: [String: ComboRange]
    let gto: GTORead?
}

/// Acompanha o range de todos os jogadores street a street.
struct RangeTracker {
    /// Rake do GG medido em 44.872 mãos reais de NL10 e NL25 (2023 e 2026): 5% do pote, com teto de US$ 1 no NL10 e
    /// US$ 2 no NL25 em mesa de 5 ou 6. O jackpot (1 bb em potes a partir de 30 bb) fica de fora.
    static let rakeRate = 0.05

    /// Teto em centavos. Com 4 jogadores é 3/4; com 2 ou 3 a amostra é mínima e metade é a melhor estimativa.
    /// Fora de NL10 e NL25 vale a mesma proporção em bb.
    static func rakeCap(bigBlind: Cents, players: Int) -> Double {
        let full = Double(bigBlind.value) * (bigBlind.value <= 10 ? 10 : 8)
        return full * (players >= 5 ? 1 : players == 4 ? 0.75 : 0.5)
    }

    let hand: ParsedHand
    let hero: String
    let precision: SolverPrecision
    private(set) var ranges: [String: ComboRange] = [:]

    init(hand: ParsedHand, hero: String, precision: SolverPrecision) {
        self.hand = hand
        self.hero = hero
        self.precision = precision
        for seat in hand.seats where seat.isDealtIn { ranges[seat.player] = VillainRange.preflop(seat.player, in: hand).range }
        // A mão que o Hero tem entra no range dele mesmo se a jogada pré-flop foi fora da referência.
        if hand.heroCards.count == 2 {
            let mine = Combo(hand.heroCards[0], hand.heroCards[1])
            let others = (ranges[hero]?.combos ?? []).filter { Set($0.cards) != Set(mine.cards) }
            ranges[hero] = ComboRange(others + [mine])
        }
    }

    /// Lê uma street inteira: devolve uma leitura por ação do Hero e deixa os ranges prontos para a próxima.
    mutating func read(board: [Card], actions: [Action], players: [String], stacks: [String: Cents], pot: Cents) -> [DecisionRead] {
        if players.count == 2, players.contains(hero), let first = actions.first?.player,
           let second = players.first(where: { $0 != first }), players.contains(first), hand.heroCards.count == 2,
           let solved = solve(board: board, actions: actions, seats: [first, second], stacks: stacks, pot: pot) {
            return solved
        }
        return approximate(board: board, actions: actions, players: players, stacks: stacks, pot: pot)
    }

    // MARK: Heads-up

    private mutating func solve(board: [Card], actions: [Action], seats: [String], stacks: [String: Cents], pot: Cents) -> [DecisionRead]? {
        let bb = Double(hand.bigBlind.value)
        let stack = Double(min(stacks[seats[0]] ?? .zero, stacks[seats[1]] ?? .zero).value)
        guard bb > 0, stack > 0, pot.value > 0 else { return nil }

        // Linha real em termos do solver. O que passa do stack efetivo volta para quem apostou.
        var line: [SolverAction] = []
        var committed = [0.0, 0.0]
        for action in actions {
            guard let player = seats.firstIndex(of: action.player) else { return nil }
            switch action.kind {
            case .fold: line.append(.fold)
            case .check: line.append(.check)
            case .call:
                committed[player] = committed[1 - player]
                line.append(.call)
            case .bet, .raise:
                let to = min(action.kind == .raise ? Double((action.toAmount ?? action.amount).value)
                                                   : committed[player] + Double(action.amount.value), stack)
                // "Raise" que só cobre o stack do outro é um call para o solver.
                if to <= committed[1 - player] {
                    line.append(.call)
                } else {
                    line.append(.bet(to: to))
                }
                committed[player] = to
            }
        }

        let combos = seats.map { seat in
            (ranges[seat] ?? ComboRange([])).combos.map {
                SolverCombo(HandEvaluator.code($0.first), HandEvaluator.code($0.second), weight: Float($0.weight))
            }
        }
        let spot = PostflopSpot(
            board: board.map(HandEvaluator.code), pot: Double(pot.value), stack: stack, ranges: combos, line: line,
            betSizes: board.count == 5 ? [0.33, 0.75, 1.5] : [0.33, 0.75],
            rakeRate: Self.rakeRate, rakeCap: Self.rakeCap(bigBlind: hand.bigBlind, players: hand.seats.count { $0.isDealtIn }),
            riversPerTurn: board.count == 3 ? precision.riversPerTurn(combos: combos[0].count + combos[1].count) : nil,
            focus: seats[0] == hero ? 0 : 1)
        guard let solver = PostflopSolver(spot) else { return nil }
        solver.solve(maxIterations: precision.maxIterations, target: board.count == 3 ? precision.target * 2 : precision.target)

        let mine = Set(hand.heroCards.map(HandEvaluator.code))
        func range(_ player: Int, _ reach: [Float]) -> ComboRange {
            let top = reach.max() ?? 0
            guard top > 0 else { return ComboRange([]) }
            return ComboRange(zip(solver.combos[player], reach).map { combo, weight in
                Combo(HandEvaluator.card(combo.a), HandEvaluator.card(combo.b), weight: Double(weight / top))
            })
        }
        let heroIndex = seats[0] == hero ? 0 : 1
        guard let combo = solver.combos[heroIndex].firstIndex(where: { [$0.a, $0.b].allSatisfy(mine.contains) }) else { return nil }

        var reads: [DecisionRead] = []
        let decisions = solver.lineDecisions()
        guard decisions.count >= line.count else { return nil }
        // Pote e apostas da street, para converter fração e nomear a ação.
        var bets = [0.0, 0.0]
        for (step, taken) in line.enumerated() {
            let decision = decisions[step]
            guard let index = decision.actions.firstIndex(of: taken) else { return nil }
            if decision.player == heroIndex {
                let facing = bets[1 - heroIndex] > bets[heroIndex]
                let evs = decision.values.map { ($0[combo] ?? 0) / bb }
                let options = decision.actions.enumerated().map { a, action in
                    GTORead.Option(choice: Self.choice(action, stack: stack, facing: facing),
                                   frequency: Double(decision.strategy[a][combo]), ev: evs[a])
                }
                let loss = max(0, evs.max()! - evs[index])
                let potNow = (Double(pot.value) + bets[0] + bets[1]) / bb
                reads.append(DecisionRead(
                    opponents: [seats[1 - heroIndex]: range(1 - heroIndex, decision.reach[1 - heroIndex])],
                    gto: GTORead(options: options, takenIndex: index, evLoss: loss, evLossPotFraction: loss / potNow)))
            }
            switch taken {
            case .call: bets[decision.player] = bets[1 - decision.player]
            case let .bet(to): bets[decision.player] = to
            case .fold, .check: break
            }
        }
        let final = solver.finalReach()
        for player in 0...1 { ranges[seats[player]] = range(player, final[player]) }
        return reads
    }

    private static func choice(_ action: SolverAction, stack: Double, facing: Bool) -> GTORead.Choice {
        switch action {
        case .fold: .fold
        case .check: .check
        case .call: .call
        case let .bet(to):
            to >= stack - 0.001 ? .allIn : facing ? .raise(to: Cents(Int64(to.rounded()))) : .bet(to: Cents(Int64(to.rounded())))
        }
    }

    // MARK: Três ou mais jogadores

    private mutating func approximate(board: [Card], actions: [Action], players: [String], stacks: [String: Cents], pot: Cents) -> [DecisionRead] {
        var active = Set(players)
        var reads: [DecisionRead] = []
        var committed: [String: Int64] = [:]
        var current = pot.value
        var lastFraction = 0.0
        for (index, action) in actions.enumerated() {
            if action.player == hero {
                reads.append(DecisionRead(opponents: ranges.filter { $0.key != hero && active.contains($0.key) }, gto: nil))
            }
            let mine = committed[action.player] ?? 0, highest = committed.values.max() ?? 0
            var to = mine
            switch action.kind {
            case .fold: active.remove(action.player)
            case .check: break
            case .call, .bet: to = mine + action.amount.value
            case .raise: to = (action.toAmount ?? action.amount).value
            }
            // Aposta maior que o stack de todos os outros vale só o que eles podem pagar.
            let cover = active.filter { $0 != action.player }.map { (stacks[$0] ?? .zero).value }.max() ?? 0
            to = max(min(to, cover), min(to, mine))
            let base = current + highest - mine
            let fraction = action.isAggressive ? (base > 0 ? Double(to - highest) / Double(base) : 1) : lastFraction
            if let range = ranges[action.player] {
                ranges[action.player] = PostflopModel.update(
                    range, action: action.kind, potFraction: action.kind == .raise ? lastFraction : fraction,
                    closes: index == actions.count - 1, board: board)
            }
            lastFraction = fraction
            committed[action.player] = to
            current += to - mine
        }
        return reads
    }
}
