/// O que o Hero tem numa street: a mão feita em relação ao board e os draws.
///
/// Diferente da categoria crua do avaliador: par do board não conta como par do Hero, e o par é classificado
/// pela posição no board (top pair, middle pair, overpair...).
public struct HandStrength: Hashable, Sendable {
    public enum Made: String, Hashable, Sendable, CaseIterable, Comparable {
        /// Nada além do que está no board.
        case nothing
        /// Par abaixo da menor carta do board (pocket pair) ou pareando a menor carta.
        case bottomPair
        /// Pocket pair entre as cartas do board, ou pareando uma carta do meio.
        case middlePair
        /// Pareou a maior carta do board com kicker até 9.
        case topPairWeakKicker
        /// Pareou a maior carta do board com kicker T ou melhor.
        case topPair
        /// Pocket pair acima de todas as cartas do board.
        case overpair
        case twoPair
        /// Pocket pair + carta do board.
        case set
        /// Uma carta na mão + par no board.
        case trips
        case straight
        case flush
        case fullHouse
        case quads
        case straightFlush

        public static func < (lhs: Made, rhs: Made) -> Bool {
            allCases.firstIndex(of: lhs)! < allCases.firstIndex(of: rhs)!
        }

        /// Duas pares ou melhor.
        public var isStrong: Bool { self >= .twoPair }
    }

    public enum Draw: String, Hashable, Sendable, CaseIterable {
        case flushDraw
        /// Oito outs de sequência (inclui double gutshot).
        case openEnded
        case gutshot
    }

    public let made: Made
    public let draws: Set<Draw>

    public init(made: Made, draws: Set<Draw> = []) {
        self.made = made
        self.draws = draws
    }

    /// Flush draw ou sequência aberta: mão que continua por equity.
    public var hasStrongDraw: Bool { draws.contains(.flushDraw) || draws.contains(.openEnded) }

    /// `nil` sem duas cartas, sem flop ou com carta repetida.
    public init?(hole: [Card], board: [Card]) {
        guard hole.count == 2, (3...5).contains(board.count), Set(hole + board).count == hole.count + board.count
        else { return nil }
        let value = HandEvaluator.evaluate(hole + board)
        let category = HandEvaluator.category(of: value)
        let boardRanks = board.map(\.rank)
        let distinct = Array(Set(boardRanks)).sorted(by: >)
        let (a, b) = (hole[0].rank, hole[1].rank)
        let pocket = a == b
        func pairClass(_ rank: Card.Rank, kicker: Card.Rank?) -> Made {
            if pocket {
                if rank > distinct[0] { return .overpair }
                if rank < distinct.last! { return .bottomPair }
                return .middlePair
            }
            if rank == distinct[0] { return (kicker ?? .two) >= .ten ? .topPair : .topPairWeakKicker }
            if rank == distinct.last!, distinct.count > 1 { return .bottomPair }
            return .middlePair
        }
        /// Par que vem da mão do Hero (não só do board), com o kicker.
        func heroPair() -> Made? {
            if pocket { return boardRanks.contains(a) ? nil : pairClass(a, kicker: nil) }
            let hitsA = boardRanks.contains(a), hitsB = boardRanks.contains(b)
            switch (hitsA, hitsB) {
            case (true, false): return pairClass(a, kicker: b)
            case (false, true): return pairClass(b, kicker: a)
            case (true, true): return .twoPair
            default: return nil
            }
        }

        var made: Made
        switch category {
        case .highCard:
            made = .nothing
        case .pair:
            made = heroPair() ?? .nothing
        case .twoPair:
            // Board pareado + um par do Hero conta como esse par; par só no board não conta.
            made = heroPair() ?? .nothing
        case .trips:
            if pocket, boardRanks.contains(a) {
                made = .set
            } else if boardRanks.contains(a) || boardRanks.contains(b) {
                made = .trips
            } else {
                made = .nothing
            }
        case .straight, .flush, .fullHouse, .quads, .straightFlush:
            // Mesma mão que o board sozinho (board de 5 cartas): Hero joga o board.
            if board.count == 5, HandEvaluator.evaluate(board) == value {
                made = .nothing
            } else {
                made = switch category {
                case .straight: .straight
                case .flush: .flush
                case .fullHouse: .fullHouse
                case .quads: .quads
                default: .straightFlush
                }
            }
        }

        var draws: Set<Draw> = []
        if board.count < 5, made < .straight {
            draws = Self.draws(hole: hole, board: board)
        }
        self.init(made: made, draws: draws)
    }

    private static func draws(hole: [Card], board: [Card]) -> Set<Draw> {
        var result: Set<Draw> = []
        for suit in Card.Suit.allCases {
            let heroSuited = hole.filter { $0.suit == suit }.count
            if heroSuited > 0, heroSuited + board.filter({ $0.suit == suit }).count == 4 {
                result.insert(.flushDraw)
            }
        }
        // Ranks que completam sequência usando pelo menos uma carta do Hero.
        func mask(_ cards: [Card]) -> UInt16 {
            cards.reduce(0) { $0 | (1 << UInt16($1.rank.rawValue - 2)) }
        }
        let all = mask(hole + board), boardOnly = mask(board)
        guard !hasStraight(all) else { return result }
        var outs = 0
        for r in 0..<13 {
            let bit = UInt16(1) << UInt16(r)
            guard all & bit == 0 else { continue }
            if hasStraight(all | bit), !hasStraight(boardOnly | bit) { outs += 1 }
        }
        if outs >= 2 { result.insert(.openEnded) } else if outs == 1 { result.insert(.gutshot) }
        return result
    }

    static func hasStraight(_ mask: UInt16) -> Bool {
        let wheel: UInt16 = 0b1_0000_0000_1111
        if mask & wheel == wheel { return true }
        for low in 0...8 {
            let window: UInt16 = 0b11111 << UInt16(low)
            if mask & window == window { return true }
        }
        return false
    }
}
