/// Monta a árvore: ações com os tamanhos reais no caminho da linha jogada, tamanhos padrão no resto,
/// e uma cópia de cada street por carta que chega.
struct TreeBuilder {
    let spot: PostflopSpot
    let boardMask: UInt64
    let counts: (Int, Int)
    var nodes: [PostflopSolver.Node] = []
    var actionLists: [[SolverAction]] = []
    private var actionListIndex: [[SolverAction]: Int32] = [:]
    /// Por nó: índice em `actionLists` (-1 se não for decisão).
    var actionIndex: [Int32] = []
    var dataCount = 0
    var boards: [UInt64] = []
    private var boardIndex: [UInt64: Int] = [:]
    var lineNodes: [Int] = []

    /// Raises de tamanho normal por street antes de sobrar só o all-in: um na street raiz, nenhum nas futuras.
    private static func maxRaises(rootStreet: Bool) -> Int { rootStreet ? 2 : 1 }

    init(spot: PostflopSpot, boardMask: UInt64, counts: (Int, Int)) {
        self.spot = spot
        self.boardMask = boardMask
        self.counts = counts
    }

    struct State {
        var board: UInt64
        var boardCount: Int
        /// Investido desde o começo da street raiz, por jogador.
        var invested = (0.0, 0.0)
        /// Investido na street atual, por jogador.
        var street = (0.0, 0.0)
        var toAct = 0
        var raises = 0
        var checked = false
        /// Passo da linha real; `nil` = fora dela.
        var step: Int?
        var isRootStreet: Bool

        func inStreet(_ p: Int) -> Double { p == 0 ? street.0 : street.1 }
        func total(_ p: Int) -> Double { p == 0 ? invested.0 : invested.1 }
        mutating func put(_ p: Int, to amount: Double) {
            let added = amount - inStreet(p)
            if p == 0 { street.0 = amount; invested.0 += added } else { street.1 = amount; invested.1 += added }
        }
    }

    mutating func build() {
        nodes = [.init(kind: .action)]
        actionIndex = [-1]
        fill(0, State(board: boardMask, boardCount: spot.board.count, step: 0, isRootStreet: true))
    }

    private mutating func reserve(_ count: Int) -> Int {
        let first = nodes.count
        for _ in 0..<count {
            nodes.append(.init(kind: .action))
            actionIndex.append(-1)
        }
        return first
    }

    private mutating func fill(_ index: Int, _ state: State) {
        let player = state.toAct
        let options = self.options(state)
        nodes[index].kind = .action
        nodes[index].player = player
        nodes[index].invested = state.invested
        nodes[index].childCount = options.count
        nodes[index].data = dataCount
        dataCount += options.count * (player == 0 ? counts.0 : counts.1)
        if let known = actionListIndex[options] {
            actionIndex[index] = known
        } else {
            actionIndex[index] = Int32(actionLists.count)
            actionListIndex[options] = Int32(actionLists.count)
            actionLists.append(options)
        }
        if let step = state.step {
            lineNodes.append(index)
            if step < spot.line.count, let taken = options.firstIndex(of: spot.line[step]) { nodes[index].taken = taken }
        }
        let first = reserve(options.count)
        nodes[index].firstChild = first

        for (a, action) in options.enumerated() {
            let child = first + a
            var next = state
            next.toAct = 1 - player
            if let step = state.step {
                next.step = step < spot.line.count && spot.line[step] == action ? step + 1 : nil
            }
            switch action {
            case .fold:
                nodes[child].kind = .fold
                nodes[child].player = player
                nodes[child].invested = state.invested
            case .check:
                if state.checked { closeStreet(child, next) } else {
                    next.checked = true
                    fill(child, next)
                }
            case .call:
                next.put(player, to: state.inStreet(1 - player))
                closeStreet(child, next)
            case let .bet(to):
                next.put(player, to: to)
                next.raises += 1
                fill(child, next)
            }
        }
    }

    private func options(_ state: State) -> [SolverAction] {
        let player = state.toAct
        let mine = state.inStreet(player), theirs = state.inStreet(1 - player)
        /// Total da street que equivale a all-in.
        let maximum = mine + spot.stack - state.total(player)
        let pot = spot.pot + state.invested.0 + state.invested.1
        let toCall = theirs - mine
        var result: [SolverAction] = toCall > 0 ? [.fold, .call] : [.check]
        guard theirs < maximum - 0.001 else { return result }

        // Tamanho real primeiro; os padrões entram se forem bem diferentes dele.
        var sizes: [Double] = []
        if let step = state.step, step < spot.line.count, case let .bet(to) = spot.line[step] { sizes.append(to) }
        /// Quem interessa apostou aqui: o tamanho dele vai ser julgado contra mais alternativas.
        let judged = !sizes.isEmpty && spot.focus == player
        let defaults: [Double]
        if toCall > 0 {
            if judged, let raises = spot.judgedRaiseSizes, state.raises < Self.maxRaises(rootStreet: state.isRootStreet) {
                defaults = raises.map { theirs + (pot + toCall) * $0 }
            } else if state.raises < Self.maxRaises(rootStreet: state.isRootStreet) {
                defaults = [theirs + (pot + toCall) * spot.raiseSize]
            } else {
                // Raise all-in muito maior que o pote quase não é usado e dobra a árvore.
                defaults = maximum - theirs <= (pot + toCall) * 3 ? [maximum] : []
            }
        } else {
            // Streets futuras usam um tamanho só, para a árvore caber.
            let full = state.isRootStreet && (spot.focus == nil || spot.focus == player)
            let middle = spot.betSizes.count > 1 ? spot.betSizes[1] : spot.betSizes[0]
            let fractions = judged ? spot.judgedBetSizes ?? spot.betSizes : full ? spot.betSizes : [middle]
            defaults = fractions.map { pot * $0 }
        }
        // Tamanhos próximos têm EV quase igual e só aumentam a árvore.
        let distinct = judged ? 1.2 : 1.35
        for size in defaults {
            // Perto do all-in vira all-in.
            let to = size >= mine + (maximum - mine) * 0.67 ? maximum : size
            if !sizes.contains(where: { max($0, to) / min($0, to) < distinct }) { sizes.append(to) }
        }
        // All-in como opção quando o SPR é baixo.
        if maximum - theirs <= (pot + toCall) * 1.5, !sizes.contains(where: { maximum / $0 < 1.2 }) { sizes.append(maximum) }
        result += sizes.sorted().map { .bet(to: $0) }
        return result
    }

    private mutating func closeStreet(_ index: Int, _ state: State) {
        nodes[index].invested = state.invested
        if state.boardCount == 5 {
            nodes[index].kind = .showdown
            nodes[index].showdown = showdown(state.board)
            return
        }
        nodes[index].kind = .chance
        let cards = self.cards(state.board)
        let live = 52 - state.boardCount
        nodes[index].scale = Float(live) / Float(cards.count) / Float(live - 4)
        let allIn = state.invested.0 >= spot.stack - 0.001 || state.invested.1 >= spot.stack - 0.001
        let first = reserve(cards.count)
        nodes[index].firstChild = first
        nodes[index].childCount = cards.count
        for (k, card) in cards.enumerated() {
            var next = State(board: state.board | 1 << UInt64(card), boardCount: state.boardCount + 1,
                             invested: state.invested, step: nil, isRootStreet: false)
            next.toAct = 0
            nodes[first + k].card = card
            if allIn { closeStreet(first + k, next) } else { fill(first + k, next) }
            nodes[first + k].card = card
        }
    }

    private mutating func showdown(_ board: UInt64) -> Int {
        if let known = boardIndex[board] { return known }
        boards.append(board)
        boardIndex[board] = boards.count - 1
        return boards.count - 1
    }

    /// Cartas que podem chegar. Com limite, uma amostra espaçada por rank, deslocada a cada turn para que o conjunto
    /// dos turns cubra os rivers por igual.
    private func cards(_ board: UInt64) -> [Int] {
        let live = (0..<52).filter { board & 1 << UInt64($0) == 0 }
        guard spot.board.count == 3, board != boardMask, let limit = spot.riversPerTurn, limit < live.count else { return live }
        let turn = (board & ~boardMask).trailingZeroBitCount
        let offset = Double(turn * 31 % 52) / 52
        return (0..<limit).map { live[Int((Double($0) + offset) * Double(live.count) / Double(limit))] }
    }
}
