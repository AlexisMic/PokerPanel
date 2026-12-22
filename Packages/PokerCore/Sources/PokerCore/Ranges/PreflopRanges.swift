/// Ranges de referência 100bb 6-max para NL10, escritos a partir do `NL10_6max_preflop_and_benchmarks.md`
/// do projeto. NÃO são saída de solver: o app chama de "range de referência", nunca de GTO.
///
/// Cada ação tem duas faixas: `core` (sempre joga) e `borderline` (mão mista; jogar ou não nunca é desvio).
/// As faixas de RFI batem com as do prompt do coach (UTG 14-16%, HJ 18-20%, CO 26-29%, BTN 43-48%, SB 38-45%).
public struct PreflopRange: Hashable, Sendable {
    public let core: HandRange
    public let borderline: HandRange

    init(core: String, borderline: String = "") {
        // Tabelas fixas e cobertas por teste: erro de notação aqui é bug de programação.
        let c = try! HandRange(core)
        self.core = c
        self.borderline = (try! HandRange(borderline)).subtracting(c)
    }

    /// Core mais borderline.
    public var all: HandRange { core.union(borderline) }
}

public enum PreflopRanges {
    /// Pote não aberto: raise ou fold (limp nunca).
    public static func rfi(_ position: Position) -> PreflopRange? { rfiTable[position] }

    /// Hero contra um open sem callers: 3bet e call. SB é 3bet ou fold (call só contra BTN).
    public static func vsOpen(hero: Position, opener: Position) -> (threeBet: PreflopRange, call: PreflopRange)? {
        guard hero.seatOrder > opener.seatOrder else { return nil }
        switch hero {
        case .hj, .co, .btn: return ipTable[opener]
        case .sb: return sbTable[opener]
        case .bb: return bbTable[opener]
        case .utg: return nil
        }
    }

    // MARK: Tabelas

    static let rfiTable: [Position: PreflopRange] = [
        .utg: .init(core: "66+, A2s+, KTs+, QTs+, JTs, T9s, 98s, AJo+, KQo",
                    borderline: "55, 44, 87s, 76s, ATo, KJo"),
        .hj: .init(core: "44+, A2s+, K9s+, Q9s+, J9s+, T9s, 98s, 87s, ATo+, KQo, KJo",
                   borderline: "33, 22, 76s, 65s, 54s, A9o, QJo"),
        .co: .init(core: "22+, A2s+, K6s+, Q8s+, J8s+, T8s+, 97s+, 86s+, 76s, 65s, A9o+, KTo+, QTo+, JTo",
                   borderline: "K5s, Q7s, 75s, 54s, A8o, K9o, Q9o, J9o, T9o"),
        .btn: .init(core: "22+, A2s+, K2s+, Q4s+, J6s+, T6s+, 96s+, 85s+, 75s+, 64s+, 54s, A2o+, K8o+, Q9o+, J9o+, T9o",
                    borderline: "43s, Q3s, Q2s, J5s, T5s, 95s, 74s, 53s, 98o, K7o, Q8o, J8o, T8o"),
        .sb: .init(core: "22+, A2s+, K2s+, Q5s+, J7s+, T7s+, 97s+, 86s+, 75s+, 65s, 54s, A2o+, K9o+, QTo+, JTo",
                   borderline: "Q4s, Q3s, J6s, T6s, 96s, 85s, 64s, 43s, K8o, K7o, Q9o, J9o, T9o, 98o"),
    ]

    /// HJ, CO e BTN contra open (em posição). A tabela depende só do abridor.
    static let ipTable: [Position: (threeBet: PreflopRange, call: PreflopRange)] = [
        .utg: (.init(core: "QQ+, AKs, AKo", borderline: "A5s, A4s"),
               .init(core: "77-JJ, AQs, AJs, KQs", borderline: "66, JTs, T9s, AQo")),
        .hj: (.init(core: "QQ+, AKs, AKo", borderline: "JJ, AQs, A5s, A4s"),
              .init(core: "66-JJ, AQs-ATs, KQs, KJs, QJs, JTs", borderline: "55, T9s, 98s, AQo, KQo")),
        .co: (.init(core: "QQ+, AKs, AKo",
                    borderline: "JJ, TT, AQs, AQo, A5s-A2s, KTs, K9s, Q9s, 87s, 76s, 65s"),
              .init(core: "55-JJ, AQs-ATs, AQo, KQs, KJs, QJs, JTs, T9s", borderline: "44, 98s, 87s, KQo, AJo")),
    ]

    /// SB contra open: 3bet ou fold; contra BTN, call com pares médios e broadways suited é aceitável.
    static let sbTable: [Position: (threeBet: PreflopRange, call: PreflopRange)] = [
        .utg: (.init(core: "QQ+, AKs, AKo", borderline: "JJ, AQs, A5s"), .init(core: "")),
        .hj: (.init(core: "QQ+, AKs, AKo", borderline: "JJ, TT, AQs, AJs, KQs, A5s, A4s"), .init(core: "")),
        .co: (.init(core: "TT+, AQs+, AKo", borderline: "99, 88, AJs, ATs, KQs, KJs, AQo, A5s-A2s"),
              .init(core: "")),
        .btn: (.init(core: "TT+, AJs+, KQs, AQo+",
                     borderline: "99-77, ATs, KJs, KTs, K9s, QJs, JTs, AJo, KQo, A5s-A2s"),
               .init(core: "", borderline: "99-66, KQs, KJs, QJs, JTs")),
    ]

    /// BB contra open: 3bet e call (defesa). Faixas de defesa do doc: UTG 18-22%, HJ 22-26%, CO 28-33%,
    /// BTN 38-45%, SB 45-55%.
    static let bbTable: [Position: (threeBet: PreflopRange, call: PreflopRange)] = [
        .utg: (.init(core: "QQ+, AKs, AKo", borderline: "JJ, AQs, A5s"),
               .init(core: "22-JJ, A2s-AQs, KTs+, QTs+, JTs, T9s, 98s, AQo, AJo, KQo",
                     borderline: "87s, 76s, 65s, K9s, ATo, KJo")),
        .hj: (.init(core: "QQ+, AKs, AKo", borderline: "JJ, AQs, A5s, A4s"),
              .init(core: "22-JJ, A2s-AQs, K9s+, Q9s+, J9s+, T9s, 98s, 87s, 76s, AQo, AJo, ATo, KQo, KJo",
                    borderline: "65s, 54s, T8s, K8s, A9o, QJo, KTo")),
        .co: (.init(core: "QQ+, AKs, AKo", borderline: "JJ, TT, AQs, AQo, A5s-A2s, KJs, 76s"),
              .init(core: """
                    22-JJ, A2s-AQs, K7s+, Q8s+, J8s+, T8s+, 97s+, 87s, 86s, 76s, 65s, 54s, \
                    AQo, AJo, ATo, A9o, KQo, KJo, KTo, QJo, QTo, JTo
                    """,
                    borderline: "K6s, K5s, Q7s, 75s, 64s, A8o, A7o, K9o, Q9o, J9o, T9o")),
        .btn: (.init(core: "TT+, AQs+, AKo", borderline: "99, 88, AJs, ATs, AQo, A5s-A2s, KJs, KQs, 87s, 76s, 65s"),
               .init(core: """
                     22-99, A2s-AJs, K2s+, Q5s+, J7s+, T7s+, 96s+, 86s, 85s, 75s, 74s, 65s, 64s, 54s, 53s, 43s, \
                     A2o-AJo, K8o+, Q9o+, J9o+, T9o, 98o
                     """,
                     borderline: "Q4s, Q3s, Q2s, J6s, J5s, T6s, 95s, 63s, 42s, K7o, K6o, K5o, Q8o, J8o, T8o, 97o, 87o")),
        .sb: (.init(core: "TT+, AJs+, KQs, AQo+",
                    borderline: "99, 88, 77, ATs, A9s, A5s-A2s, KJs, KTs, QJs, JTs, T9s, 87s, 76s, AJo, KQo"),
              .init(core: """
                    22-99, A2s-ATs, K2s+, Q2s+, J4s+, T5s+, 95s+, 85s+, 74s+, 63s+, 53s+, 43s, \
                    A2o-AJo, K5o+, Q8o+, J8o+, T8o+, 97o+, 87o
                    """,
                    borderline: "J3s, J2s, T4s, 94s, 84s, 52s, 42s, 32s, K4o, K3o, Q7o, Q6o, J7o, T7o, 96o, 86o, 76o, 65o")),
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
