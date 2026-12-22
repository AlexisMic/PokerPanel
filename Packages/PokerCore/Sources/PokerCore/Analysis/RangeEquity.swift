import PokerSolver

/// Um combo específico de duas cartas com peso (1 = presente no range).
public struct Combo: Hashable, Sendable {
    public let first: Card
    public let second: Card
    public var weight: Double

    public init(_ first: Card, _ second: Card, weight: Double = 1) {
        self.first = first
        self.second = second
        self.weight = weight
    }

    public var cards: [Card] { [first, second] }

    /// Todos os combos de uma classe ("AKs" = 4, "AKo" = 12, "QQ" = 6).
    public static func combos(of holeClass: HoleCardClass) -> [Combo] {
        var result: [Combo] = []
        let suits = Card.Suit.allCases
        for (i, s1) in suits.enumerated() {
            for (j, s2) in suits.enumerated() {
                if holeClass.isPair {
                    guard j > i else { continue }
                } else if holeClass.suited {
                    guard i == j else { continue }
                } else {
                    guard i != j else { continue }
                }
                result.append(Combo(Card(rank: holeClass.high, suit: s1), Card(rank: holeClass.low, suit: s2)))
            }
        }
        return result
    }

    public static func combos(of range: HandRange) -> [Combo] {
        range.classes.flatMap { combos(of: $0) }
    }
}

/// Range de um oponente como lista de combos com peso.
public struct ComboRange: Hashable, Sendable {
    public var combos: [Combo]

    public init(_ combos: [Combo]) { self.combos = combos }
    public init(_ range: HandRange) { combos = Combo.combos(of: range) }

    public var totalWeight: Double { combos.reduce(0) { $0 + $1.weight } }

    /// Tira os combos que usam cartas já vistas.
    public func removing(_ dead: [Card]) -> ComboRange {
        let set = Set(dead)
        return ComboRange(combos.filter { !set.contains($0.first) && !set.contains($0.second) })
    }

    /// Força para ordenar combos: valor do avaliador, com flush draw e sequência aberta valendo
    /// como um par fraco (continuam na mão). Par só do board não conta.
    public static func score(_ hole: [Card], board: [Card]) -> Double {
        let value = Double(HandEvaluator.evaluate(hole + board))
        guard let strength = HandStrength(hole: hole, board: board) else { return value }
        let pairBase = Double(HandEvaluator.Category.pair.rawValue << 20)
        switch strength.made {
        case .nothing:
            // Sem nada do Hero: abaixo de qualquer par real; draws forte no topo dessa faixa.
            let draw = strength.hasStrongDraw ? 0.9 : strength.draws.contains(.gutshot) ? 0.4 : 0
            return pairBase * 0.5 + draw * pairBase * 0.5 + value / 1_000_000
        default:
            return value + (strength.hasStrongDraw ? 4096 : 0)
        }
    }
}

/// Equity do Hero contra os ranges dos oponentes por Monte Carlo com semente fixa.
public enum RangeEquity {
    /// Fração do pote que o Hero leva em média (empates divididos). `nil` se algum range ficar vazio.
    /// Heads-up no turn e no river a conta é exata; no resto, Monte Carlo.
    public static func equity(hero: [Card], board: [Card], opponents: [ComboRange],
                              samples: Int = 4_000, seed: UInt64 = 0xA11_E9) -> Double? {
        precondition(hero.count == 2 && board.count <= 5)
        let dead = hero + board
        let ranges = opponents.map { $0.removing(dead) }
        guard !ranges.isEmpty, ranges.allSatisfy({ $0.totalWeight > 0 }) else { return nil }
        if ranges.count == 1, board.count >= 4 { return exact(hero: hero, board: board, villain: ranges[0]) }
        let cumulative = ranges.map { range -> [Double] in
            var acc = 0.0
            return range.combos.map { acc += $0.weight; return acc }
        }

        var rng = SplitMix64(seed: seed)
        func uniform() -> Double { Double(rng.next() >> 11) / Double(1 << 53) }
        func pick(_ index: Int) -> Combo {
            let target = uniform() * cumulative[index].last!
            var lo = 0, hi = cumulative[index].count - 1
            while lo < hi {
                let mid = (lo + hi) / 2
                if cumulative[index][mid] < target { lo = mid + 1 } else { hi = mid }
            }
            return ranges[index].combos[lo]
        }

        let deadCodes = Set(dead.map(HandEvaluator.code))
        let deck = (0..<52).map(HandEvaluator.Code.init).filter { !deadCodes.contains($0) }
        let missing = 5 - board.count
        var heroBase: (UInt16, UInt16, UInt16, UInt16) = (0, 0, 0, 0)
        for card in dead { HandEvaluator.add(HandEvaluator.code(card), to: &heroBase) }
        var boardBase: (UInt16, UInt16, UInt16, UInt16) = (0, 0, 0, 0)
        for card in board { HandEvaluator.add(HandEvaluator.code(card), to: &boardBase) }

        var won = 0.0, runs = 0
        var used = Set<HandEvaluator.Code>()
        var villains: [[HandEvaluator.Code]] = []
        var shuffled = deck
        var attempts = 0
        while runs < samples, attempts < samples * 20 {
            attempts += 1
            used.removeAll(keepingCapacity: true)
            villains.removeAll(keepingCapacity: true)
            var ok = true
            for index in ranges.indices {
                let combo = pick(index)
                let codes = [HandEvaluator.code(combo.first), HandEvaluator.code(combo.second)]
                if used.contains(codes[0]) || used.contains(codes[1]) { ok = false; break }
                used.insert(codes[0]); used.insert(codes[1])
                villains.append(codes)
            }
            guard ok else { continue }

            // Runout com as cartas que sobram.
            var runout: [HandEvaluator.Code] = []
            var j = 0
            while runout.count < missing {
                let k = j + Int(rng.next() % UInt64(shuffled.count - j))
                shuffled.swapAt(j, k)
                if !used.contains(shuffled[j]) { runout.append(shuffled[j]) }
                j += 1
                if j >= shuffled.count { break }
            }
            guard runout.count == missing else { continue }

            var heroSuits = heroBase
            var common = boardBase
            for code in runout {
                HandEvaluator.add(code, to: &heroSuits)
                HandEvaluator.add(code, to: &common)
            }
            let heroValue = HandEvaluator.evaluate(suits: heroSuits)
            var best: UInt32 = 0
            for codes in villains {
                var suits = common
                for code in codes { HandEvaluator.add(code, to: &suits) }
                best = max(best, HandEvaluator.evaluate(suits: suits))
            }
            if heroValue > best {
                won += 1
            } else if heroValue == best {
                let ties = 1 + villains.filter { codes in
                    var suits = common
                    for code in codes { HandEvaluator.add(code, to: &suits) }
                    return HandEvaluator.evaluate(suits: suits) == heroValue
                }.count
                won += 1 / Double(ties)
            }
            runs += 1
        }
        return runs > 0 ? won / Double(runs) : nil
    }

    private static func exact(hero: [Card], board: [Card], villain: ComboRange) -> Double {
        func mask(_ cards: [Card]) -> UInt64 { cards.reduce(0) { $0 | 1 << UInt64(HandEvaluator.code($1)) } }
        let heroMask = mask(hero), boardMask = mask(board)
        let combos = villain.combos.map { (mask: mask($0.cards), weight: $0.weight) }
        let rivers: [UInt64] = board.count == 5 ? [0] : (0..<52).map { 1 << UInt64($0) }.filter { $0 & (heroMask | boardMask) == 0 }
        var won = 0.0, total = 0.0
        for river in rivers {
            let full = boardMask | river
            let mine = SevenCard.evaluate(full | heroMask)
            for combo in combos where combo.mask & river == 0 {
                let theirs = SevenCard.evaluate(full | combo.mask)
                won += combo.weight * (mine > theirs ? 1 : mine == theirs ? 0.5 : 0)
                total += combo.weight
            }
        }
        return total > 0 ? won / total : 0
    }
}
