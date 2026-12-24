import PokerSolver

/// Contra quem a mão é analisada. `gto` é o padrão e o da análise oficial; os outros são oponentes que o usuário marca
/// no "E se?": mudam os ranges pré-flop por ação e, heads-up, a estratégia depois do flop.
///
/// Os números são estimativas para 6-max de limites baixos, não medidas: ver `preflop` e `postflop`.
public enum VillainStyle: String, Hashable, Sendable, CaseIterable {
    case gto, nit, tag, lag, fish, maniac

    /// Largura do range de cada ação em relação ao de referência.
    struct PreflopWidths: Hashable, Sendable {
        /// Abrir o pote com raise.
        let open: Double
        /// Pagar um raise ou um reraise.
        let call: Double
        /// 3bet contra um open.
        let threeBet: Double
        /// 4bet em diante.
        let reraise: Double
        let limp: Double
    }

    /// Partem dos protótipos de VPIP/PFR do `PlayerClassifier` contra os ~24/19 da referência. O nit abre e paga pouco;
    /// o fish paga muito e quase não dá reraise; o maniac alarga tudo. A referência de 3bet é a do solver (~10%), bem
    /// acima do que se vê no NL10, então ali os perfis apertados cortam mais do que no 4bet.
    var preflop: PreflopWidths {
        switch self {
        case .gto: PreflopWidths(open: 1, call: 1, threeBet: 1, reraise: 1, limp: 1)
        case .nit: PreflopWidths(open: 0.55, call: 0.6, threeBet: 0.35, reraise: 0.7, limp: 0.6)
        case .tag: PreflopWidths(open: 0.95, call: 0.8, threeBet: 0.75, reraise: 0.9, limp: 0.8)
        case .lag: PreflopWidths(open: 1.35, call: 1.3, threeBet: 1.2, reraise: 1.6, limp: 1.2)
        case .fish: PreflopWidths(open: 0.8, call: 2.2, threeBet: 0.2, reraise: 0.35, limp: 1.3)
        case .maniac: PreflopWidths(open: 2, call: 1.8, threeBet: 1.6, reraise: 3, limp: 1.6)
        }
    }

    /// Tendências depois do flop, em fração do pote. `nil` = joga o equilíbrio.
    var postflop: StrategyBias? {
        switch self {
        case .gto: nil
        case .nit: StrategyBias(bet: .init(bluff: -0.2, value: 0), raise: .init(bluff: -0.25, value: -0.05), call: -0.15)
        case .tag: StrategyBias(bet: .init(bluff: 0.02, value: 0.02), raise: .init(bluff: -0.04, value: 0), call: -0.03)
        case .lag: StrategyBias(bet: .init(bluff: 0.12, value: 0.06), raise: .init(bluff: 0.1, value: 0.04), call: 0.02)
        case .fish: StrategyBias(bet: .init(bluff: -0.25, value: -0.08), raise: .init(bluff: -0.3, value: -0.2), call: 0.3)
        case .maniac: StrategyBias(bet: .init(bluff: 0.3, value: 0.15), raise: .init(bluff: 0.25, value: 0.12), call: 0.08)
        }
    }
}

extension VillainStyle: Codable {
    /// Aceita os perfis da primeira versão do "E se?", que só mudavam a largura do range em todas as ações: `loose`
    /// alargava também os raises, então é o LAG e não o fish.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        let legacy: [String: VillainStyle] = ["tight": .nit, "standard": .gto, "loose": .lag]
        guard let style = VillainStyle(rawValue: raw) ?? legacy[raw] else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Perfil desconhecido: \(raw)")
        }
        self = style
    }
}

extension HoleCardClass {
    /// Pontuação de Chen, sem arredondar: ordena as mãos por jogabilidade pré-flop.
    var chenScore: Double {
        func points(_ rank: Card.Rank) -> Double {
            switch rank {
            case .ace: 10
            case .king: 8
            case .queen: 7
            case .jack: 6
            default: Double(rank.rawValue) / 2
            }
        }
        if isPair { return max(points(high) * 2, 5) }
        let gap = high.rawValue - low.rawValue - 1
        let penalties: [Double] = [0, 1, 2, 4]
        let penalty = penalties[safe: gap] ?? 5
        let connected = gap <= 1 && high < .queen ? 1.0 : 0
        return points(high) + (suited ? 2 : 0) - penalty + connected
    }

    /// Da melhor para a pior. Empates pela carta alta, depois a baixa, depois suited.
    static let byStrength: [HoleCardClass] = all.sorted {
        ($0.chenScore, $0.high.rawValue, $0.low.rawValue, $0.suited ? 1 : 0)
            > ($1.chenScore, $1.high.rawValue, $1.low.rawValue, $1.suited ? 1 : 0)
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

extension ComboRange {
    /// Peso de cada classe de mão, pelo índice dela. Supõe o mesmo peso em todos os naipes, como nos ranges pré-flop.
    private var classWeights: [Double] {
        var weights = [Double](repeating: 0, count: HoleCardClass.all.count)
        for combo in combos {
            if let holeClass = HoleCardClass(cards: combo.cards) { weights[holeClass.index] = combo.weight }
        }
        return weights
    }

    /// Range com `width` vezes o tamanho deste: mais estreito perde primeiro as mãos mais fracas
    /// (o nit larga o T7s antes do TT, mesmo que o solver dê 3bet sempre com o primeiro e às vezes com o segundo);
    /// mais largo acrescenta as próximas mais fortes.
    ///
    /// `raising` = o range com que a referência aumentaria em vez de fazer esta ação, e a largura dele para este
    /// jogador. O que ele aumenta não está aqui, e o que deixou de aumentar está: o fish paga com AK.
    func scaled(by width: Double, raising: (range: ComboRange, width: Double)? = nil) -> ComboRange {
        let reference = classWeights
        let raised = raising?.range.classWeights
        let raises = raising.map { $0.range.scaled(by: $0.width).classWeights }
        func size(_ holeClass: HoleCardClass) -> Double { Double(holeClass.combos) }
        /// Quanto da classe sobra para esta ação, e quanto ela já tem antes de alargar.
        func available(_ index: Int) -> Double { 1 - (raises?[index] ?? 0) }
        func base(_ index: Int) -> Double {
            min(reference[index] + max(0, (raised?[index] ?? 0) - (raises?[index] ?? 0)), available(index))
        }

        let target = min(totalWeight * width, 1326)
        let start = HoleCardClass.all.reduce(0) { $0 + base($1.index) * size($1) }
        let narrows = start >= target
        var total = narrows ? 0 : start
        var weights = [Double](repeating: 0, count: reference.count)
        for holeClass in HoleCardClass.byStrength {
            let index = holeClass.index
            // A classe na fronteira entra só com o peso que falta para a largura.
            let missing = max(0, target - total) / size(holeClass)
            let kept = narrows ? 0 : base(index)
            let added = min((narrows ? base(index) : available(index)) - kept, missing)
            weights[index] = kept + added
            total += added * size(holeClass)
        }
        return ComboRange(HoleCardClass.all.filter { weights[$0.index] > 1e-9 }.flatMap { holeClass in
            Combo.combos(of: holeClass).map { Combo($0.first, $0.second, weight: weights[holeClass.index]) }
        })
    }
}
