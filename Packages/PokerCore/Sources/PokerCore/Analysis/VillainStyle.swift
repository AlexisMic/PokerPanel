/// Como o usuário descreve um oponente: muda o range pré-flop estimado, não a estratégia dele depois do flop.
public enum VillainStyle: String, Codable, Hashable, Sendable, CaseIterable {
    case tight, standard, loose

    /// Largura do range em relação ao estimado. Aproximação para 6-max: quem entra em ~24% das mãos no padrão
    /// entra em ~15% quando tight e em ~38% quando loose.
    var width: Double {
        switch self {
        case .tight: 0.6
        case .standard: 1
        case .loose: 1.6
        }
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
    /// Estreita ou alarga um range pré-flop. Tight fica com as mãos mais fortes do range; loose acrescenta as próximas
    /// mais fortes que faltam, menos as de `raising`, que esse jogador teria aumentado em vez de pagar.
    func adjusted(to style: VillainStyle, raising: HandRange = HandRange()) -> ComboRange {
        guard style != .standard else { return self }
        var weights = [Double](repeating: 0, count: HoleCardClass.all.count)
        for combo in combos {
            if let holeClass = HoleCardClass(cards: combo.cards) { weights[holeClass.index] = combo.weight }
        }
        let target = min(totalWeight * style.width, 1326)
        var total = style == .tight ? 0 : totalWeight
        for holeClass in HoleCardClass.byStrength {
            let size = Double(holeClass.combos), current = weights[holeClass.index]
            // A classe na fronteira entra só com o peso que falta para a largura.
            let missing = max(0, target - total) / size
            if style == .tight {
                weights[holeClass.index] = min(current, missing)
                total += weights[holeClass.index] * size
            } else if !raising.contains(holeClass) {
                let added = min(1 - current, missing)
                weights[holeClass.index] += added
                total += added * size
            }
        }
        return ComboRange(HoleCardClass.all.filter { weights[$0.index] > 1e-9 }.flatMap { holeClass in
            Combo.combos(of: holeClass).map { Combo($0.first, $0.second, weight: weights[holeClass.index]) }
        })
    }
}
