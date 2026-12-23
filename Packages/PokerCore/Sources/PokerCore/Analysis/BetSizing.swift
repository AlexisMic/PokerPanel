/// Julgamento do tamanho de um bet ou raise do Hero, separado do julgamento da ação.
///
/// Heads-up no pós-flop vem do solver: EV perdido para o melhor tamanho. No pré-flop e com três ou mais jogadores não
/// há solver, só faixas de referência; por isso ali o pior veredito é `questionable`, nunca `mistake`.
public struct SizingRead: Hashable, Sendable {
    public enum Direction: String, Hashable, Sendable {
        case onTarget, tooSmall, tooBig
    }

    public enum Basis: Hashable, Sendable {
        /// Melhor tamanho no equilíbrio e quanto o tamanho usado perde para ele, em bb.
        case solver(best: GTORead.Choice, evLoss: Double)
        /// Faixa de referência do total do raise, em bb.
        case bigBlinds(ClosedRange<Double>)
        /// Faixa de referência em fração do pote (raise: o aumento sobre o pote depois do call).
        case potFraction(ClosedRange<Double>)
        /// A referência é ir all-in (5bet em diante, ou stack curto para o raise normal).
        case allIn
    }

    public let verdict: HandAnalysis.Verdict
    public let direction: Direction
    public let basis: Basis

    /// EV perdido em bb só pelo tamanho. `nil` sem solver.
    public var evLossBB: Double? { if case let .solver(_, loss) = basis { loss } else { nil } }

    public var severity: HandAnalysis.Severity? {
        verdict == .mistake ? evLossBB.map(HandAnalysis.Severity.init(evLossBB:)) : nil
    }

    /// Veredito para cor e ícone: um erro leve não pesa na tela como um grave.
    public var visualVerdict: HandAnalysis.Verdict { severity == .minor ? .questionable : verdict }

    // MARK: Solver

    /// `nil` se a ação do Hero não foi bet nem raise para o solver.
    init?(_ gto: GTORead) {
        guard let best = gto.bestSizeIndex, let loss = gto.sizeLoss else { return nil }
        verdict = HandAnalysis.verdict(evLoss: loss, potFraction: loss / gto.potBB).0
        // Diferença dentro da margem do solver não aponta direção. As opções vêm em ordem de tamanho.
        direction = verdict == .good || best == gto.takenIndex ? .onTarget : best > gto.takenIndex ? .tooSmall : .tooBig
        basis = .solver(best: gto.options[best].choice, evLoss: loss)
    }

    // MARK: Referência

    private init(_ value: Double, target: ClosedRange<Double>, fineRatio: Double, basis: Basis) {
        let ratio = value < target.lowerBound ? target.lowerBound / max(value, 0.001)
            : value > target.upperBound ? value / target.upperBound : 1
        verdict = ratio <= 1.1 ? .good : ratio <= fineRatio ? .fine : .questionable
        direction = verdict == .good ? .onTarget : value < target.lowerBound ? .tooSmall : .tooBig
        self.basis = basis
    }

    private init(allInVerdict verdict: HandAnalysis.Verdict) {
        self.verdict = verdict
        direction = verdict == .good ? .onTarget : .tooSmall
        basis = .allIn
    }

    /// Situação de um raise pré-flop. Valores em bb.
    struct PreflopSpot {
        /// Raises antes do Hero: 0 = open ou iso, 1 = 3bet ou squeeze, 2 = 4bet...
        var raises: Int
        var limpers: Int
        /// Quem pagou o último raise.
        var callers: Int
        /// Total do último raise (ou do maior blind/straddle, sem raise).
        var facing: Double
        var position: Position?
        /// Hero age depois do último raiser no pós-flop.
        var inPosition: Bool
        /// Total com que o Hero fica all-in contra o maior stack que ainda está na mão.
        var maximum: Double
    }

    /// Faixas do `NL10_6max_preflop_and_benchmarks.md` (open, 3bet e squeeze). Iso (+1 bb por limper), 4bet
    /// (2 a 2,5x o 3bet, um pouco mais fora de posição) e 5bet all-in são a convenção de 100 bb, que o doc não cobre.
    static func preflop(raiseTo: Double, _ spot: PreflopSpot) -> SizingRead {
        let to = min(raiseTo, spot.maximum)
        let isAllIn = to >= spot.maximum * 0.99
        let callers = Double(spot.callers), limpers = Double(spot.limpers)
        let target: ClosedRange<Double>
        switch spot.raises {
        case 0 where spot.limpers == 0:
            target = switch spot.position {
            case .sb: (3 * spot.facing)...(3 * spot.facing)
            case .btn: (2.2 * spot.facing)...(2.5 * spot.facing)
            default: (2.5 * spot.facing)...(2.5 * spot.facing)
            }
        case 0:
            // Dos blinds joga fora de posição contra quem deu limp, menos o BB contra só o SB.
            let blind = spot.position == .sb || (spot.position == .bb && !spot.inPosition)
            target = ((blind ? 3.5 : 2.5) * spot.facing + limpers)...((blind ? 5 : 4) * spot.facing + limpers)
        case 1:
            let x = spot.inPosition ? 3.0...3.2 : 3.6...4.4
            target = ((x.lowerBound + callers) * spot.facing + limpers)...((x.upperBound + callers) * spot.facing + limpers)
        case 2:
            let x = spot.inPosition ? 2.0...2.5 : 2.2...2.8
            target = ((x.lowerBound + callers / 2) * spot.facing)...((x.upperBound + callers / 2) * spot.facing)
        default:
            // Do 5bet em diante, até ~150 bb, sobra pouco stack atrás para um raise menor.
            if isAllIn { return SizingRead(allInVerdict: .good) }
            if spot.maximum <= 150 { return SizingRead(allInVerdict: to >= spot.maximum * 0.67 ? .good : .fine) }
            target = (2 * spot.facing)...(2.5 * spot.facing)
        }
        // O raise normal já compromete o stack: all-in é o tamanho certo.
        if target.lowerBound >= spot.maximum * 0.4, isAllIn { return SizingRead(allInVerdict: .good) }
        if target.lowerBound >= spot.maximum * 0.67 { return SizingRead(allInVerdict: to >= spot.maximum * 0.67 ? .good : .fine) }
        return SizingRead(to, target: target, fineRatio: 1.35, basis: .bigBlinds(target))
    }

    /// Pós-flop sem solver. Faixas largas de propósito: com mais gente no pote o tamanho depende muito do board, e as
    /// referências só concordam que no flop o tamanho pequeno a médio é o padrão.
    static func multiway(potFraction: Double, street: Street, isRaise: Bool, isAllIn: Bool) -> SizingRead {
        let target: ClosedRange<Double> = if isRaise { 0.4...1 } else {
            switch street {
            case .preflop, .flop: 0.25...0.66
            case .turn: 0.33...0.75
            case .river: 0.33...1
            }
        }
        // Quem não tem mais stack não podia apostar mais.
        if isAllIn, potFraction < target.lowerBound { return SizingRead(allInVerdict: .good) }
        return SizingRead(potFraction, target: target, fineRatio: 1.5, basis: .potFraction(target))
    }
}
