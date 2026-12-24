/// Ranges de referência 100bb 6-max para NL10.
///
/// Open e 3bet são frequências de solver (`PreflopSolverTables.swift`). Os calls contra open continuam sendo a tabela
/// escrita a partir do `NL10_6max_preflop_and_benchmarks.md`, porque o solver usado paga menos do que deveria. Por
/// isso o app chama tudo de "range de referência", nunca de GTO.
///
/// Cada ação tem duas faixas para o veredito: `core` (jogar é certo) e `borderline` (mista ou de EV quase igual ao do
/// fold; jogar ou não nunca é desvio). `weight(of:)` é a frequência com que a mão entra no range.
public struct PreflopRange: Hashable, Sendable {
    public let core: HandRange
    public let borderline: HandRange
    /// Só as mãos cuja frequência não é a da faixa delas (1 no núcleo, 0,5 na borda).
    private let frequencies: [HoleCardClass: Double]

    init(core: HandRange, borderline: HandRange, frequencies: [HoleCardClass: Double] = [:]) {
        self.core = core
        self.borderline = borderline.subtracting(core)
        self.frequencies = frequencies
    }

    init(core: String, borderline: String = "") {
        // Tabelas fixas e cobertas por teste: erro de notação aqui é bug de programação.
        self.init(core: try! HandRange(core), borderline: try! HandRange(borderline))
    }

    /// Tabela com frequência: `"88+, AJs:93"` é 88+ sempre e AJs 93% das vezes, nas duas faixas.
    init(weightedCore: String, borderline: String = "") {
        let core = Self.frequencies(weightedCore), mixed = Self.frequencies(borderline)
        self.init(core: HandRange(core.keys), borderline: HandRange(mixed.keys),
                  frequencies: mixed.merging(core) { $1 })
    }

    /// Core mais borderline.
    public var all: HandRange { core.union(borderline) }

    /// Frequência da mão nesta ação, de 0 a 1. Pode ser 0 na borda: o solver não joga, mas jogar custa quase nada.
    public func weight(of hand: HoleCardClass) -> Double {
        frequencies[hand] ?? (core.contains(hand) ? 1 : borderline.contains(hand) ? 0.5 : 0)
    }

    /// Porcentagem das 1.326 combinações, contando a frequência de cada mão.
    public var weightedPercent: Double {
        HoleCardClass.all.reduce(0) { $0 + weight(of: $1) * Double($1.combos) } / 13.26
    }

    private static func frequencies(_ notation: String) -> [HoleCardClass: Double] {
        var result: [HoleCardClass: Double] = [:]
        for item in notation.split(separator: ",") {
            let parts = item.split(separator: ":")
            let frequency = parts.count == 1 ? 1 : Double(parts[1])! / 100
            for hand in try! RangeNotation.parse(String(parts[0])) { result[hand] = frequency }
        }
        return result
    }
}

public enum PreflopRanges {
    struct Matchup: Hashable {
        let hero: Position
        let opener: Position
    }

    /// Pote não aberto: raise ou fold (limp nunca).
    public static func rfi(_ position: Position) -> PreflopRange? { rfiTable[position] }

    /// Hero contra um open sem callers: 3bet e call.
    public static func vsOpen(hero: Position, opener: Position) -> (threeBet: PreflopRange, call: PreflopRange)? {
        vsOpenTable[Matchup(hero: hero, opener: opener)]
    }

    private static let vsOpenTable: [Matchup: (threeBet: PreflopRange, call: PreflopRange)] =
        Dictionary(uniqueKeysWithValues: threeBetTable.map { matchup, solver in
            let calls = switch matchup.hero {
            case .sb: sbCalls[matchup.opener]
            case .bb: bbCalls[matchup.opener]
            default: ipCalls[matchup.opener]
            }
            return (matchup, (solver.threeBet, call(calls ?? PreflopRange(core: ""), threeBet: solver.threeBet, flat: solver.flat)))
        })

    /// O call da tabela sem a parte que é 3bet. Mão que só dá 3bet sai do call; mão de 3bet misto que a tabela não
    /// paga entra com a frequência de call do solver, para o que sobra dela não virar fold.
    private static func call(_ table: PreflopRange, threeBet: PreflopRange, flat: PreflopRange) -> PreflopRange {
        let kept = table.all.classes.filter { threeBet.weight(of: $0) < 1 }
        let added = flat.all.subtracting(table.all).classes
        var frequencies: [HoleCardClass: Double] = [:]
        for hand in kept { frequencies[hand] = min(table.weight(of: hand), 1 - threeBet.weight(of: hand)) }
        for hand in added { frequencies[hand] = flat.weight(of: hand) }
        return PreflopRange(core: HandRange(kept.filter(table.core.contains) + added.filter(flat.core.contains)),
                            borderline: HandRange(kept + added), frequencies: frequencies)
    }

    // MARK: Calls

    /// HJ, CO e BTN contra open (em posição). A tabela depende só do abridor.
    private static let ipCalls: [Position: PreflopRange] = [
        .utg: .init(core: "77-JJ, AQs, AJs, KQs", borderline: "66, JTs, T9s, AQo"),
        .hj: .init(core: "66-JJ, AQs-ATs, KQs, KJs, QJs, JTs", borderline: "55, T9s, 98s, AQo, KQo"),
        .co: .init(core: "55-JJ, AQs-ATs, AQo, KQs, KJs, QJs, JTs, T9s", borderline: "44, 98s, 87s, KQo, AJo"),
    ]

    /// SB contra open: 3bet ou fold; contra BTN, call com pares médios e broadways suited é aceitável.
    private static let sbCalls: [Position: PreflopRange] = [
        .btn: .init(core: "", borderline: "99-66, KQs, KJs, QJs, JTs"),
    ]

    /// BB contra open.
    private static let bbCalls: [Position: PreflopRange] = [
        .utg: .init(core: "22-JJ, A2s-AQs, KTs+, QTs+, JTs, T9s, 98s, AQo, AJo, KQo",
                     borderline: "87s, 76s, 65s, K9s, ATo, KJo"),
        .hj: .init(core: "22-JJ, A2s-AQs, K9s+, Q9s+, J9s+, T9s, 98s, 87s, 76s, AQo, AJo, ATo, KQo, KJo",
                    borderline: "65s, 54s, T8s, K8s, A9o, QJo, KTo"),
        .co: .init(core: """
                22-JJ, A2s-AQs, K7s+, Q8s+, J8s+, T8s+, 97s+, 87s, 86s, 76s, 65s, 54s, \
                AQo, AJo, ATo, A9o, KQo, KJo, KTo, QJo, QTo, JTo
                """,
                borderline: "K6s, K5s, Q7s, 75s, 64s, A8o, A7o, K9o, Q9o, J9o, T9o"),
        .btn: .init(core: """
                 22-99, A2s-AJs, K2s+, Q5s+, J7s+, T7s+, 96s+, 86s, 85s, 75s, 74s, 65s, 64s, 54s, 53s, 43s, \
                 A2o-AJo, K8o+, Q9o+, J9o+, T9o, 98o
                 """,
                 borderline: "Q4s, Q3s, Q2s, J6s, J5s, T6s, 95s, 63s, 42s, K7o, K6o, K5o, Q8o, J8o, T8o, 97o, 87o"),
        .sb: .init(core: """
                22-99, A2s-ATs, K2s+, Q2s+, J4s+, T5s+, 95s+, 85s+, 74s+, 63s+, 53s+, 43s, \
                A2o-AJo, K5o+, Q8o+, J8o+, T8o+, 97o+, 87o
                """,
                borderline: "J3s, J2s, T4s, 94s, 84s, 52s, 42s, 32s, K4o, K3o, Q7o, Q6o, J7o, T7o, 96o, 86o, 76o, 65o"),
    ]
}

extension Position {
    /// Ordem de ação depois do flop: SB 0, BB 1, UTG 2 ... BTN 5.
    var postflopOrder: Int { (seatOrder + 2) % 6 }

    /// Ordem de ação no pré-flop: UTG 0 ... BB 5.
    var seatOrder: Int {
        switch self {
        case .utg: 0
        case .hj: 1
        case .co: 2
        case .btn: 3
        case .sb: 4
        case .bb: 5
        }
    }
}
