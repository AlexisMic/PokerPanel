import Dispatch
import Foundation
import Synchronization

/// Solver heads-up pós-flop: CFR com desconto (DCFR) sobre os combos dos dois ranges.
///
/// Dado o range de cada um e os tamanhos de aposta da árvore, converge para um equilíbrio de Nash.
/// `exploitability` mede a distância que falta. O resultado é GTO *para esses ranges e tamanhos*.
public final class PostflopSolver {
    enum Kind { case action, chance, fold, showdown }

    struct Node {
        var kind: Kind
        /// Quem age (action) ou quem foldou (fold).
        var player = 0
        var firstChild = 0
        var childCount = 0
        /// Posição dos dados do nó em `regrets`/`strategySum`.
        var data = 0
        var invested = (0.0, 0.0)
        /// Índice em `showdowns` (showdown) ou carta que chegou (filhos de um nó de chance).
        var showdown = -1
        var card = -1
        var scale: Float = 1
        /// Ação da linha real neste nó (-1 = nó fora da linha).
        var taken = -1
    }

    /// Frequência mínima da ação que aconteceu, para todo combo ("mão trêmula"). Sem ela, uma linha que o
    /// equilíbrio nunca joga deixaria o range de quem a jogou indefinido, e o resto da mão sem solução.
    static let tremble: Float = 0.05

    /// Combos de cada jogador em ordem de força num board completo. Bloqueados pelo board ficam de fora.
    private struct Showdown {
        var first: Side
        var second: Side
    }

    /// Em ordem crescente de força, com as cartas copiadas na mesma ordem para a leitura ser sequencial.
    private struct Side {
        let count: Int
        let order: UnsafeMutablePointer<Int32>
        let strength: UnsafeMutablePointer<UInt32>
        let a: UnsafeMutablePointer<UInt8>
        let b: UnsafeMutablePointer<UInt8>

        init(_ combos: [SolverCombo], board: UInt64) {
            var list: [(index: Int32, strength: UInt32)] = []
            list.reserveCapacity(combos.count)
            for (i, combo) in combos.enumerated() where combo.mask & board == 0 {
                list.append((Int32(i), SevenCard.evaluate(board | combo.mask)))
            }
            list.sort { ($0.strength, $0.index) < ($1.strength, $1.index) }
            count = list.count
            order = .allocate(capacity: count)
            strength = .allocate(capacity: count)
            a = .allocate(capacity: count)
            b = .allocate(capacity: count)
            for (k, item) in list.enumerated() {
                order[k] = item.index
                strength[k] = item.strength
                a[k] = combos[Int(item.index)].a
                b[k] = combos[Int(item.index)].b
            }
        }
        func free() { order.deallocate(); strength.deallocate(); a.deallocate(); b.deallocate() }
    }

    /// Cópia dos combos em ponteiros: no percurso paralelo, retain/release de arrays compartilhados custa caro.
    private struct Cards {
        let count: Int
        let a: UnsafeMutablePointer<UInt8>
        let b: UnsafeMutablePointer<UInt8>
        /// Combo igual no range do outro jogador (-1 = não tem), para o ajuste de cartas repetidas.
        let twin: UnsafeMutablePointer<Int32>
        /// Combos que usam cada carta: os da carta `c` estão em `holders[start[c]..<start[c + 1]]`.
        let holders: UnsafeMutablePointer<Int32>
        let start: UnsafeMutablePointer<Int>

        init(_ combos: [SolverCombo], other: [SolverCombo]) {
            count = combos.count
            a = .allocate(capacity: count)
            b = .allocate(capacity: count)
            twin = .allocate(capacity: count)
            var index: [UInt64: Int32] = [:]
            for (i, combo) in other.enumerated() { index[combo.mask] = Int32(i) }
            for (i, combo) in combos.enumerated() {
                a[i] = combo.a
                b[i] = combo.b
                twin[i] = index[combo.mask] ?? -1
            }
            holders = .allocate(capacity: count * 2)
            start = .allocate(capacity: 53)
            var next = 0
            for card in 0..<52 {
                start[card] = next
                for (i, combo) in combos.enumerated() where Int(combo.a) == card || Int(combo.b) == card {
                    holders[next] = Int32(i)
                    next += 1
                }
            }
            start[52] = next
        }

        /// Zera os combos que usam `card`.
        func clear(_ values: UnsafeMutablePointer<Float>, card: Int) {
            for k in start[card]..<start[card + 1] { values[Int(holders[k])] = 0 }
        }
        func free() { a.deallocate(); b.deallocate(); twin.deallocate(); holders.deallocate(); start.deallocate() }
    }

    public let spot: PostflopSpot
    public let combos: [[SolverCombo]]
    /// Nós de decisão no caminho da linha real: um por ação de `spot.line`, mais o nó seguinte se for decisão.
    private let lineNodes: [Int]
    private let nodes: UnsafeMutableBufferPointer<Node>
    private let actions: [[SolverAction]]
    private let actionIndex: [Int32]
    private let showdowns: UnsafeMutableBufferPointer<Showdown>
    private let boardCount: Int
    private let pool: ScratchPool
    private let cards: (Cards, Cards)
    private let regrets: UnsafeMutableBufferPointer<Float>
    private let strategySum: UnsafeMutableBufferPointer<Float>
    private(set) var iterations = 0
    /// Quem deixou de jogar o equilíbrio (`deviate`) e com que tendências.
    private var deviation: (player: Int, bias: StrategyBias)?

    /// `nil` se algum range ficar vazio nesse board.
    public init?(_ spot: PostflopSpot) {
        precondition(spot.ranges.count == 2 && (3...5).contains(spot.board.count))
        let boardMask = spot.board.reduce(UInt64(0)) { $0 | 1 << UInt64($1) }
        let combos = spot.ranges.map { $0.filter { $0.mask & boardMask == 0 && $0.weight > 0 } }
        guard combos.allSatisfy({ !$0.isEmpty }), spot.pot > 0 else { return nil }
        self.spot = spot
        self.combos = combos

        var builder = TreeBuilder(spot: spot, boardMask: boardMask, counts: (combos[0].count, combos[1].count))
        builder.build()
        nodes = .allocate(capacity: builder.nodes.count)
        _ = nodes.initialize(from: builder.nodes)
        actions = builder.actionLists
        actionIndex = builder.actionIndex
        lineNodes = builder.lineNodes
        regrets = .allocate(capacity: max(1, builder.dataCount))
        regrets.initialize(repeating: 0)
        strategySum = .allocate(capacity: max(1, builder.dataCount))
        strategySum.initialize(repeating: 0)
        showdowns = .allocate(capacity: max(1, builder.boards.count))
        _ = showdowns.initialize(from: builder.boards.map { board in
            Showdown(first: Side(combos[0], board: board), second: Side(combos[1], board: board))
        })
        boardCount = builder.boards.count
        pool = ScratchPool(size: (combos[0].count + combos[1].count) * 10 * 40 + 4096)
        cards = (Cards(combos[0], other: combos[1]), Cards(combos[1], other: combos[0]))
    }

    deinit {
        for i in 0..<boardCount { showdowns[i].first.free(); showdowns[i].second.free() }
        showdowns.deallocate()
        nodes.deallocate()
        cards.0.free()
        cards.1.free()
        regrets.deallocate()
        strategySum.deallocate()
    }

    /// Memória dos dados de estratégia, em bytes.
    var dataBytes: Int { regrets.count * 8 }
    var nodeCount: Int { nodes.count }

    // MARK: Resolver

    /// Itera até a exploitability cair abaixo de `target` (fração do pote) ou chegar em `maxIterations`.
    /// Para antes se a `Task` atual for cancelada. Devolve a exploitability final, em fração do pote.
    @discardableResult
    public func solve(maxIterations: Int = 300, target: Double = 0.005, checkEvery: Int = 25) -> Double {
        precondition(deviation == nil, "A estratégia do equilíbrio já foi trocada")
        var last = Double.infinity
        while iterations < maxIterations, !Task.isCancelled {
            iterate()
            if iterations % checkEvery == 0 {
                last = exploitability()
                if last <= target { return last }
            }
        }
        return last.isFinite ? last : exploitability()
    }

    private func iterate() {
        iterations += 1
        for player in 0...1 { _ = run(player, .train) }
    }

    /// Quanto os dois ganhariam, na média, trocando para a melhor resposta (fração do pote).
    public func exploitability() -> Double {
        // Com rake o jogo não é de soma zero: compara a melhor resposta com o valor da própria estratégia.
        var total = 0.0
        for player in 0...1 {
            let best = expected(run(player, .bestResponse), player), own = expected(run(player, .average), player)
            total += best - own
        }
        return total / 2 / spot.pot
    }

    /// EV médio do range de `player`, em fichas a partir do começo da street (inclui a parte do pote que ele leva).
    public func rangeEV(_ player: Int) -> Double { expected(run(player, .average), player) }

    /// EV por combo de `player` no começo da street, em fichas. `nil` = nenhum combo do outro é compatível.
    public func comboEVs(_ player: Int) -> [Double?] {
        let values = run(player, .average), mass = opponentMass(player, reach: combos[1 - player].map(\.weight))
        return values.indices.map { mass[$0] > 1e-6 ? Double(values[$0] / mass[$0]) : nil }
    }

    private func expected(_ values: [Float], _ player: Int) -> Double {
        var sum = 0.0, mass = 0.0
        let live = opponentMass(player, reach: combos[1 - player].map(\.weight))
        for (i, combo) in combos[player].enumerated() {
            sum += Double(values[i]) * Double(combo.weight)
            mass += Double(live[i]) * Double(combo.weight)
        }
        return mass > 0 ? sum / mass : 0
    }

    /// Peso dos combos do oponente que não dividem carta com cada combo de `player`.
    private func opponentMass(_ player: Int, reach: [Float]) -> [Float] {
        var perCard = [Float](repeating: 0, count: 52)
        var total: Float = 0
        for (i, combo) in combos[1 - player].enumerated() {
            total += reach[i]
            perCard[Int(combo.a)] += reach[i]
            perCard[Int(combo.b)] += reach[i]
        }
        return combos[player].enumerated().map { i, combo in
            let same = (player == 0 ? cards.0 : cards.1).twin[i]
            return max(0, total - perCard[Int(combo.a)] - perCard[Int(combo.b)] + (same >= 0 ? reach[Int(same)] : 0))
        }
    }

    // MARK: Oponente fora do equilíbrio

    /// Troca a estratégia de `player`, já resolvida, pela de alguém com essas tendências que não se adapta ao outro.
    ///
    /// Em cada nó, a frequência de cada ação parte da do equilíbrio e muda com quanto a ação vale para a mão, somado o
    /// `bias`. As mãos quase indiferentes mudam primeiro, e ninguém folda o nuts. Daí em diante `lineDecisions` dá ao
    /// outro jogador o EV da melhor resposta, não o do equilíbrio. Chamar uma vez, depois de `solve`.
    public func deviate(_ player: Int, by bias: StrategyBias) {
        precondition(deviation == nil)
        deviation = (player, bias)
        _ = run(player, .deviate)
    }

    /// Reescreve a estratégia do nó. `values` = valor contrafactual de cada ação por combo; `sigma` = estratégia do
    /// equilíbrio, que sai trocada pela nova.
    private func deviate(_ node: Node, _ me: Int, by bias: StrategyBias, values: UnsafePointer<Float>,
                         sigma: UnsafeMutablePointer<Float>, theirs: UnsafePointer<Float>, actions list: [SolverAction]) {
        let my = me == 0 ? cards.0 : cards.1, their = me == 0 ? cards.1 : cards.0
        let count = my.count, actionCount = node.childCount
        let pot = Float(spot.pot + node.invested.0 + node.invested.1)
        let invested = Float(me == 0 ? node.invested.0 : node.invested.1)
        // O que a mão vale sem aumentar o pote: o EV de dar check ou de pagar, com o que o jogador já pôs de volta.
        let call = list.firstIndex(of: .call), passive = call ?? 0
        let toCall = call == nil ? 0 : abs(Float(node.invested.0 - node.invested.1))
        let aggression = call == nil ? bias.bet : bias.raise
        let total = strategySum.baseAddress! + node.data
        withPerCard { perCard in
            var sum: Float = 0
            for i in 0..<their.count {
                sum += theirs[i]
                perCard[Int(their.a[i])] += theirs[i]
                perCard[Int(their.b[i])] += theirs[i]
            }
            withUnsafeTemporaryAllocation(of: Float.self, capacity: actionCount) { logits in
                for i in 0..<count {
                    let same = my.twin[i] >= 0 ? theirs[Int(my.twin[i])] : 0
                    let mass = sum - perCard[Int(my.a[i])] - perCard[Int(my.b[i])] + same
                    // Nó aonde o outro nunca chega: sem valor para comparar, só as tendências contam.
                    let scale = mass > 1e-6 ? 1 / (mass * pot) : 0
                    let share = (values[passive * count + i] * scale * pot + invested + toCall) / (pot + toCall)
                    let aggressive = aggression.bonus(share: scale > 0 ? share : 0.5)
                    var top = -Float.infinity
                    for a in 0..<actionCount {
                        var frequency = sigma[a * count + i]
                        if node.taken >= 0 {
                            frequency = max(0, frequency - (a == node.taken ? Self.tremble : 0)) / (1 - Self.tremble)
                        }
                        let prior = frequency * (1 - StrategyBias.exploration) + StrategyBias.exploration / Float(actionCount)
                        let bonus: Float = switch list[a] {
                        case .fold, .check: 0
                        case .call: Float(bias.call)
                        case .bet: aggressive
                        }
                        logits[a] = log(prior) + (values[a * count + i] * scale + bonus) / StrategyBias.temperature
                        top = max(top, logits[a])
                    }
                    var norm: Float = 0
                    for a in 0..<actionCount {
                        logits[a] = exp(logits[a] - top)
                        norm += logits[a]
                    }
                    for a in 0..<actionCount {
                        sigma[a * count + i] = logits[a] / norm
                        total[a * count + i] = logits[a] / norm
                    }
                }
            }
        }
    }

    // MARK: Leitura da linha real

    /// Uma decisão no caminho da linha real, com a estratégia média de equilíbrio.
    public struct LineDecision: Sendable {
        public let player: Int
        public let actions: [SolverAction]
        /// `strategy[ação][combo]`, combos na ordem de `combos[player]`.
        public let strategy: [[Float]]
        /// Peso de cada combo de cada jogador ao chegar no nó (no equilíbrio, com a frequência mínima de `tremble` por
        /// ação da linha).
        public let reach: [[Float]]
        /// EV de cada ação por combo, em fichas a mais em relação a foldar agora. `nil` = combo não chega.
        public let values: [[Double?]]
    }

    /// Decisões da linha real, na ordem. `values` supõe os dois seguindo a estratégia média depois da ação ou, se o
    /// oponente saiu do equilíbrio (`deviate`), a melhor resposta a ele.
    public func lineDecisions() -> [LineDecision] {
        var reach = combos.map { $0.map(\.weight) }
        var result: [LineDecision] = []
        for index in lineNodes {
            let node = nodes[index]
            let player = node.player, count = combos[player].count
            let strategy = averageStrategy(index)
            let mass = opponentMass(player, reach: reach[1 - player])
            let invested = player == 0 ? node.invested.0 : node.invested.1
            let shown = node.taken < 0 || deviation?.player == player ? strategy : strategy.enumerated().map { a, row in
                row.map { max(0, $0 - (a == node.taken ? Self.tremble : 0)) / (1 - Self.tremble) }
            }
            let values = (0..<node.childCount).map { a -> [Double?] in
                let child = run(player, deviation?.player == 1 - player ? .exploit : .average, from: node.firstChild + a, reach: reach)
                return (0..<count).map { mass[$0] > 1e-6 ? Double(child[$0] / mass[$0]) + invested : nil }
            }
            result.append(LineDecision(player: player, actions: actions[Int(actionIndex[index])], strategy: shown,
                                       reach: reach, values: values))
            guard node.taken >= 0 else { break }
            for i in 0..<count { reach[player][i] *= strategy[node.taken][i] }
        }
        return result
    }

    /// Peso de cada combo depois da última ação da linha real.
    public func finalReach() -> [[Float]] {
        var reach = combos.map { $0.map(\.weight) }
        for index in lineNodes where nodes[index].taken >= 0 {
            let player = nodes[index].player
            let row = averageStrategy(index)[nodes[index].taken]
            for i in row.indices { reach[player][i] *= row[i] }
        }
        return reach
    }

    private func averageStrategy(_ index: Int) -> [[Float]] {
        let node = nodes[index], count = combos[node.player].count
        var buffer = [Float](repeating: 0, count: node.childCount * count)
        buffer.withUnsafeMutableBufferPointer {
            Self.normalize(strategySum.baseAddress! + node.data, into: $0.baseAddress!, actions: node.childCount, count: count)
        }
        return (0..<node.childCount).map { a in Array(buffer[a * count..<(a + 1) * count]) }
    }

    // MARK: Percurso

    private enum Mode {
        case train, average, bestResponse
        /// Melhor resposta sem a frequência mínima da linha real: o que o jogador ganha se usar tudo o que sabe do outro.
        case exploit
        /// Troca a estratégia do jogador pela de `deviation`, das folhas para a raiz.
        case deviate
    }

    /// Memória de rascunho em pilha: cada nível da recursão pega e devolve o que usa.
    private struct Scratch {
        var next: UnsafeMutablePointer<Float>
        mutating func take(_ n: Int) -> UnsafeMutablePointer<Float> {
            defer { next += n }
            return next
        }
    }

    private struct Discount {
        let positive: Float, negative: Float, strategy: Float
        init(_ t: Int) {
            let x = Float(t - 1)
            let p = x * x.squareRoot()
            positive = p / (p + 1)
            negative = 0.5
            let s = x / (x + 1)
            strategy = s * s
        }
    }

    private func run(_ player: Int, _ mode: Mode, from node: Int = 0, reach: [[Float]]? = nil) -> [Float] {
        let reach = reach ?? combos.map { $0.map(\.weight) }
        var out = [Float](repeating: 0, count: combos[player].count)
        let memory = pool.take()
        defer { pool.give(memory) }
        var scratch = Scratch(next: memory)
        reach[player].withUnsafeBufferPointer { mine in
            reach[1 - player].withUnsafeBufferPointer { theirs in
                out.withUnsafeMutableBufferPointer { out in
                    walk(node, player, mode, Discount(iterations), mine.baseAddress!, theirs.baseAddress!, out.baseAddress!,
                         &scratch, parallel: true)
                }
            }
        }
        return out
    }

    /// Blocos de rascunho reaproveitados entre tarefas: alocar um por carta serializava os núcleos no kernel.
    /// O tamanho cobre a profundidade máxima da árvore (cada nível usa no máximo ~10 vetores de combos).
    private final class ScratchPool: Sendable {
        private struct Block: @unchecked Sendable { let pointer: UnsafeMutablePointer<Float> }
        private let free = Mutex<[Block]>([])
        private let size: Int

        init(size: Int) { self.size = size }
        deinit { free.withLock { $0.forEach { $0.pointer.deallocate() } } }

        func take() -> UnsafeMutablePointer<Float> {
            free.withLock { $0.popLast() }?.pointer ?? .allocate(capacity: size)
        }
        func give(_ pointer: UnsafeMutablePointer<Float>) {
            let block = Block(pointer: pointer)
            free.withLock { $0.append(block) }
        }
    }

    private struct Shared<T>: @unchecked Sendable { let value: T }

    private func walk(_ index: Int, _ me: Int, _ mode: Mode, _ discount: Discount,
                      _ mine: UnsafePointer<Float>, _ theirs: UnsafePointer<Float>,
                      _ out: UnsafeMutablePointer<Float>, _ scratch: inout Scratch, parallel: Bool) {
        let node = nodes[index]
        let my = me == 0 ? cards.0 : cards.1, their = me == 0 ? cards.1 : cards.0
        let myCount = my.count, theirCount = their.count
        let mark = scratch
        defer { scratch = mark }

        switch node.kind {
        case .fold:
            foldValues(node, me, theirs, out)
        case .showdown:
            showdownValues(node, me, theirs, out)

        case .chance:
            out.update(repeating: 0, count: myCount)
            let step = myCount * 2 + theirCount
            let buffer = scratch.take(step * node.childCount)
            func child(_ k: Int, _ scratch: inout Scratch) {
                let childIndex = node.firstChild + k
                let card = nodes[childIndex].card
                let base = buffer + k * step
                let value = base, childMine = base + myCount, childTheirs = base + myCount * 2
                childMine.update(from: mine, count: myCount)
                my.clear(childMine, card: card)
                childTheirs.update(from: theirs, count: theirCount)
                their.clear(childTheirs, card: card)
                walk(childIndex, me, mode, discount, childMine, childTheirs, value, &scratch, parallel: false)
                my.clear(value, card: card)
            }
            if parallel, node.childCount > 4 {
                // Cada carta mexe só nos dados da própria subárvore; a soma é em ordem, então é determinístico.
                let work = Shared(value: { (k: Int) in
                    let memory = self.pool.take()
                    defer { self.pool.give(memory) }
                    var local = Scratch(next: memory)
                    child(k, &local)
                })
                DispatchQueue.concurrentPerform(iterations: node.childCount) { work.value($0) }
            } else {
                for k in 0..<node.childCount { child(k, &scratch) }
            }
            for k in 0..<node.childCount {
                let value = buffer + k * step
                for i in 0..<myCount { out[i] += value[i] * node.scale }
            }

        case .action where node.player == me:
            let actionCount = node.childCount
            let values = scratch.take(actionCount * myCount)
            let sigma = scratch.take(actionCount * myCount)
            let next = scratch.take(myCount)
            let regret = regrets.baseAddress! + node.data
            if mode == .train {
                Self.normalize(regret, into: sigma, actions: actionCount, count: myCount)
                Self.applyTremble(node, sigma, count: myCount)
            } else {
                Self.normalize(strategySum.baseAddress! + node.data, into: sigma, actions: actionCount, count: myCount)
            }
            for a in 0..<actionCount {
                let s = sigma + a * myCount
                for i in 0..<myCount { next[i] = mine[i] * s[i] }
                walk(node.firstChild + a, me, mode, discount, next, theirs, values + a * myCount, &scratch, parallel: parallel)
            }
            if mode == .deviate, let bias = deviation?.bias {
                deviate(node, me, by: bias, values: values, sigma: sigma, theirs: theirs, actions: actions[Int(actionIndex[index])])
            }
            if mode == .bestResponse || mode == .exploit {
                out.update(from: values, count: myCount)
                for a in 1..<actionCount {
                    let v = values + a * myCount
                    for i in 0..<myCount { out[i] = max(out[i], v[i]) }
                }
                if node.taken >= 0, mode == .bestResponse {
                    let v = values + node.taken * myCount
                    for i in 0..<myCount { out[i] = out[i] * (1 - Self.tremble) + v[i] * Self.tremble }
                }
                return
            }
            out.update(repeating: 0, count: myCount)
            for a in 0..<actionCount {
                let v = values + a * myCount, s = sigma + a * myCount
                for i in 0..<myCount { out[i] += v[i] * s[i] }
            }
            guard mode == .train else { return }
            let sum = strategySum.baseAddress! + node.data
            for a in 0..<actionCount {
                let v = values + a * myCount, s = sigma + a * myCount
                let r = regret + a * myCount, total = sum + a * myCount
                for i in 0..<myCount {
                    let old = r[i]
                    r[i] = old * (old > 0 ? discount.positive : discount.negative) + v[i] - out[i]
                    total[i] = total[i] * discount.strategy + mine[i] * s[i]
                }
            }

        case .action:
            let actionCount = node.childCount
            let sigma = scratch.take(actionCount * theirCount)
            let next = scratch.take(theirCount)
            let value = scratch.take(myCount)
            let source = (mode == .train ? regrets : strategySum).baseAddress! + node.data
            Self.normalize(source, into: sigma, actions: actionCount, count: theirCount)
            if mode == .train { Self.applyTremble(node, sigma, count: theirCount) }
            out.update(repeating: 0, count: myCount)
            for a in 0..<actionCount {
                let s = sigma + a * theirCount
                for i in 0..<theirCount { next[i] = theirs[i] * s[i] }
                walk(node.firstChild + a, me, mode, discount, mine, next, value, &scratch, parallel: parallel)
                for i in 0..<myCount { out[i] += value[i] }
            }
        }
    }

    /// Regret matching: proporcional à parte positiva; uniforme quando nada é positivo.
    private static func normalize(_ source: UnsafePointer<Float>, into sigma: UnsafeMutablePointer<Float>, actions: Int, count: Int) {
        // Por ação, não por combo: assim cada laço vetoriza.
        withUnsafeTemporaryAllocation(of: Float.self, capacity: count) { sum in
            sum.initialize(repeating: 0)
            let sum = sum.baseAddress!
            for a in 0..<actions {
                let row = source + a * count, target = sigma + a * count
                for i in 0..<count {
                    let positive = row[i] > 0 ? row[i] : 0
                    target[i] = positive
                    sum[i] += positive
                }
            }
            let uniform = 1 / Float(actions)
            for a in 0..<actions {
                let target = sigma + a * count
                for i in 0..<count { target[i] = sum[i] > 1e-12 ? target[i] / sum[i] : uniform }
            }
        }
    }

    private static func applyTremble(_ node: Node, _ sigma: UnsafeMutablePointer<Float>, count: Int) {
        guard node.taken >= 0 else { return }
        for a in 0..<node.childCount {
            let row = sigma + a * count, extra = a == node.taken ? tremble : 0
            for i in 0..<count { row[i] = row[i] * (1 - tremble) + extra }
        }
    }

    // MARK: Folhas

    /// (ganha, empata, perde) em fichas para `me`, já com rake.
    private func payoffs(_ node: Node, _ me: Int) -> (win: Float, tie: Float, lose: Float) {
        let mine = me == 0 ? node.invested.0 : node.invested.1
        let theirs = me == 0 ? node.invested.1 : node.invested.0
        let pot = spot.pot + mine + theirs
        let net = pot - spot.fees(pot)
        return (Float(net - mine), Float(net / 2 - mine), Float(-mine))
    }

    private func foldValues(_ node: Node, _ me: Int, _ theirs: UnsafePointer<Float>, _ out: UnsafeMutablePointer<Float>) {
        let mine = me == 0 ? node.invested.0 : node.invested.1
        // A parte da aposta que ninguém pagou volta e não paga rake.
        let other = me == 0 ? node.invested.1 : node.invested.0
        let matched = min(mine, other)
        let pot = spot.pot + 2 * matched
        let payoff = node.player == me ? Float(-mine) : Float(pot - spot.fees(pot) - matched)
        let my = me == 0 ? cards.0 : cards.1, their = me == 0 ? cards.1 : cards.0
        withPerCard { perCard in
            var total: Float = 0
            for i in 0..<their.count {
                let w = theirs[i]
                total += w
                perCard[Int(their.a[i])] += w
                perCard[Int(their.b[i])] += w
            }
            for i in 0..<my.count {
                let same = my.twin[i] >= 0 ? theirs[Int(my.twin[i])] : 0
                out[i] = payoff * (total - perCard[Int(my.a[i])] - perCard[Int(my.b[i])] + same)
            }
        }
    }

    /// Uma passada em ordem de força. Com L = peso mais fraco, E = até empatar e T = total que o combo enfrenta:
    /// valor = win·L + tie·(E − L) + lose·(T − E).
    private func showdownValues(_ node: Node, _ me: Int, _ theirs: UnsafePointer<Float>, _ out: UnsafeMutablePointer<Float>) {
        let (win, tie, lose) = payoffs(node, me)
        let my = me == 0 ? cards.0 : cards.1
        out.update(repeating: 0, count: my.count)
        let showdown = showdowns[node.showdown]
        let mine = me == 0 ? showdown.first : showdown.second, other = me == 0 ? showdown.second : showdown.first
        let below = win - tie, upTo = tie - lose
        withPerCard { seen in
            var sum: Float = 0
            var j = 0, k = 0
            while k < mine.count {
                let strength = mine.strength[k]
                while j < other.count, other.strength[j] < strength {
                    let w = theirs[Int(other.order[j])]
                    sum += w
                    seen[Int(other.a[j])] += w
                    seen[Int(other.b[j])] += w
                    j += 1
                }
                var end = k
                while end < mine.count, mine.strength[end] == strength {
                    out[Int(mine.order[end])] = below * (sum - seen[Int(mine.a[end])] - seen[Int(mine.b[end])])
                    end += 1
                }
                while j < other.count, other.strength[j] == strength {
                    let w = theirs[Int(other.order[j])]
                    sum += w
                    seen[Int(other.a[j])] += w
                    seen[Int(other.b[j])] += w
                    j += 1
                }
                while k < end {
                    out[Int(mine.order[k])] += upTo * (sum - seen[Int(mine.a[k])] - seen[Int(mine.b[k])])
                    k += 1
                }
            }
            while j < other.count {
                let w = theirs[Int(other.order[j])]
                sum += w
                seen[Int(other.a[j])] += w
                seen[Int(other.b[j])] += w
                j += 1
            }
            for k in 0..<mine.count {
                let i = Int(mine.order[k])
                // O combo igual do oponente é bloqueado, mas saiu duas vezes na conta por carta.
                let same = my.twin[i] >= 0 ? theirs[Int(my.twin[i])] : 0
                out[i] += lose * (sum - seen[Int(mine.a[k])] - seen[Int(mine.b[k])]) + tie * same
            }
        }
    }

    private func withPerCard(_ body: (UnsafeMutablePointer<Float>) -> Void) {
        withUnsafeTemporaryAllocation(of: Float.self, capacity: 52) { buffer in
            buffer.initialize(repeating: 0)
            body(buffer.baseAddress!)
        }
    }
}
