/// Atualização aproximada de um range por ação, para potes com três ou mais jogadores (o solver é heads-up).
///
/// Cada combo ganha a frequência com que uma mão daquela altura no range faz a ação. As frequências são a média
/// do próprio solver em spots heads-up variados (`ggtool solver-calibration frequencies`), por faixa de força e tamanho de aposta.
/// Diferente de um corte seco, sobra sempre alguma mão fraca (blefe) e alguma mão forte que só pagou.
enum PostflopModel {
    /// Frequência por quinto do range, do mais forte ao mais fraco.
    typealias Frequencies = [Double]

    enum Size { case small, medium, large }

    static func size(_ potFraction: Double) -> Size { potFraction <= 0.4 ? .small : potFraction <= 0.9 ? .medium : .large }

    static func bet(_ size: Size) -> Frequencies {
        switch size {
        case .small: [0.22, 0.24, 0.05, 0.05, 0.10]
        case .medium: [0.34, 0.18, 0.04, 0.08, 0.15]
        case .large: [0.37, 0.04, 0.03, 0.09, 0.14]
        }
    }

    static func call(_ size: Size) -> Frequencies {
        switch size {
        case .small: [0.52, 0.92, 0.70, 0.40, 0.16]
        case .medium: [0.69, 0.85, 0.45, 0.17, 0.05]
        case .large: [0.73, 0.61, 0.19, 0.04, 0.01]
        }
    }

    static func raise(_ size: Size) -> Frequencies {
        switch size {
        case .small: [0.48, 0.06, 0.08, 0.09, 0.06]
        case .medium: [0.31, 0.04, 0.05, 0.05, 0.03]
        case .large: [0.24, 0.05, 0.04, 0.02, 0.01]
        }
    }

    /// Check de quem ainda tem gente para agir depois, e check de quem fecha a street.
    static let checkFirst: Frequencies = [0.42, 0.44, 0.65, 0.71, 0.61]
    static let checkBehind: Frequencies = [0.18, 0.58, 0.90, 0.76, 0.57]

    /// - Parameters:
    ///   - potFraction: tamanho da aposta feita (bet) ou enfrentada (call e raise), em fração do pote.
    ///   - closes: a ação fecha a street (check atrás).
    static func update(_ range: ComboRange, action: Action.Kind, potFraction: Double, closes: Bool, board: [Card]) -> ComboRange {
        let frequencies: Frequencies
        switch action {
        case .bet: frequencies = bet(size(potFraction))
        case .raise: frequencies = raise(size(potFraction))
        case .call: frequencies = call(size(potFraction))
        case .check: frequencies = closes ? checkBehind : checkFirst
        case .fold: return range
        }
        let live = range.removing(board)
        let total = live.totalWeight
        guard board.count >= 3, total > 0 else { return live }
        let sorted = live.combos.map { ($0, ComboRange.score($0.cards, board: board)) }.sorted { $0.1 > $1.1 }
        var before = 0.0
        return ComboRange(sorted.map { combo, _ in
            // Interpola entre os centros dos quintos, para não haver degrau.
            let position = min(max((before + combo.weight / 2) / total * 5 - 0.5, 0), 4)
            before += combo.weight
            let low = Int(position), high = min(low + 1, 4)
            let frequency = frequencies[low] + (frequencies[high] - frequencies[low]) * (position - Double(low))
            return Combo(combo.first, combo.second, weight: combo.weight * frequency)
        })
    }
}
