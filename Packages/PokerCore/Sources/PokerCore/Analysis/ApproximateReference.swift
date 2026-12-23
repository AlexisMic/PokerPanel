/// Veredito da ação onde não há range de referência exato nem solver: potes com limp, squeeze, 4bet fora do range,
/// stack ou mesa fora da faixa e pós-flop com três ou mais. É referência aproximada: o pior veredito é `questionable`.
enum ApproximateReference {
    typealias Judgement = (verdict: HandAnalysis.Verdict, reason: HandAnalysis.Reason)

    // MARK: Pré-flop

    /// Mãos que ganham mais aumentando do que vendo o flop barato num pote com limp.
    private static let premium = PreflopRange(core: "TT+, AQs+, AKo")
    /// Limp atrás de limp: pares, ases suited e conectadas suited.
    private static let overlimp = PreflopRange(core: "22+, A2s+, KTs+, QTs+, J9s+, T8s+, 97s+, 86s+, 75s+, 65s, 54s")
    /// Squeeze do doc do projeto: QQ+ e AK, com alguns ases baixos suited e KQs.
    private static let squeeze = PreflopRange(core: "QQ+, AKs, AKo", borderline: "JJ, TT, AQs, AJs, AQo, KQs, A5s-A2s")
    private static let shove = PreflopRange(core: "KK+", borderline: "QQ, AKs, AKo")

    /// Pote sem raise que o `PreflopClassifier` não cobriu.
    static func unraised(_ kind: Action.Kind, _ hand: HoleCardClass, position: Position?, limpers: Int, headsUpTable: Bool) -> Judgement? {
        let own = position.flatMap(PreflopRanges.rfi) ?? PreflopRanges.rfiTable[.co]!
        // Contra limp, dos blinds se aumenta menos: fora de posição e com alguém já interessado no pote.
        let raise = limpers == 0 ? own : PreflopRanges.rfiTable[position == .sb || (position == .bb && !headsUpTable && limpers > 1) ? .utg : .hj]!
        switch kind {
        case .raise, .bet:
            if raise.core.contains(hand) { return (.good, .inRange) }
            // Só dois na mesa: quase toda mão abre.
            if raise.borderline.contains(hand) || own.all.contains(hand) || headsUpTable { return (.fine, .borderline) }
            return (.questionable, .tooLoose)
        case .check:
            return premium.core.contains(hand) ? (.questionable, .missedRaise) : (.good, .freeCheck)
        case .call:
            if limpers == 0 { return headsUpTable ? (.fine, .borderline) : (.questionable, .wrongAction) }
            if premium.core.contains(hand) { return (.questionable, .missedRaise) }
            // Completar do SB custa meio bb.
            let playable = position == .sb ? VillainRange.limp : overlimp
            return playable.core.contains(hand) ? (.fine, .borderline) : (.questionable, .tooLoose)
        case .fold:
            return raise.core.contains(hand) ? (.questionable, .tooTight) : (.good, .inRange)
        }
    }

    /// Raise contra raise com uma mão que `VillainRange.continuing` não julgou: 3bet ou squeeze não coberto e 4bet em diante.
    static func reraise(_ hand: HoleCardClass, raises: Int, callers: Int, position: Position?, opener: Position?) -> Judgement {
        var core = shove.core, all = shove.all
        if raises == 1 {
            (core, all) = (squeeze.core, squeeze.all)
            if callers == 0, let position, let opener, let ranges = PreflopRanges.vsOpen(hero: position, opener: opener) {
                core = core.union(ranges.threeBet.core)
                all = all.union(ranges.threeBet.all)
            }
        }
        return core.contains(hand) ? (.good, .inRange) : all.contains(hand) ? (.fine, .borderline) : (.questionable, .tooLoose)
    }

    // MARK: Pós-flop com três ou mais

    /// Blefe sem draw forte: aceitável se o modelo de folds paga a aposta sozinho, ou se a equity passa da parte justa
    /// do pote (com quatro na mão, 25% não é mão fraca). Fora disso, sem gente suficiente para foldar, perde.
    static func bluff(equity: Double, potFraction: Double, opponents: [ComboRange], board: [Card]) -> HandAnalysis.Verdict {
        if equity >= 1 / Double(opponents.count + 1) { return .fine }
        let everyoneFolds = opponents.reduce(1.0) { $0 * foldFrequency($1, facing: potFraction, board: board) }
        // Preço do blefe: aposta sobre pote mais aposta. Num raise a fração já é sobre o pote depois do call, então o
        // risco real é um pouco maior e a conta favorece o Hero.
        return everyoneFolds >= potFraction / (1 + potFraction) ? .fine : .questionable
    }

    static func foldFrequency(_ range: ComboRange, facing potFraction: Double, board: [Card]) -> Double {
        let total = range.removing(board).totalWeight
        guard total > 0 else { return 0 }
        let stays = [Action.Kind.call, .raise].reduce(0.0) {
            $0 + PostflopModel.update(range, action: $1, potFraction: potFraction, closes: false, board: board).totalWeight
        }
        return max(0, 1 - stays / total)
    }

    /// Check sem aposta para pagar.
    static func check(equity: Double, closesAction: Bool) -> Judgement {
        if closesAction, equity >= HandAnalysis.checkBehindThreshold { return (.questionable, .checkBehindStrong) }
        return equity >= HandAnalysis.valueThreshold ? (.fine, .checkWithValue) : (.good, .checkStandard)
    }
}
