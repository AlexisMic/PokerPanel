extension CoachAdvice {
    /// Resposta ajustada ao que o app calculou, antes de salvar:
    /// - mão com erro médio ou grave fica com o selo "mistake"; com erro leve ou desvio pré-flop ela só não pode ser
    ///   "good". Um cooler com um erro leve continua cooler: não foi o erro que decidiu a mão;
    /// - nomes internos do JSON que escaparam para o texto viram palavras.
    public func aligned(with export: CoachExport, language: CoachLanguage) -> CoachAdvice {
        let hands = Dictionary(export.keyHands.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        func clean(_ text: String) -> String {
            Self.internalNames.reduce(text) {
                $0.replacing($1.name, with: language == .portuguese ? $1.portuguese : $1.english)
            }
        }
        return CoachAdvice(
            summary: clean(summary), sampleWarning: clean(sampleWarning), resultVsLuck: clean(resultVsLuck),
            leaks: leaks.map {
                Leak(title: clean($0.title), priority: $0.priority, evidence: clean($0.evidence), fix: clean($0.fix),
                     handIDs: $0.handIDs, leakKey: $0.leakKey)
            },
            strengths: strengths.map(clean),
            handNotes: handNotes.map { note in
                HandNote(handID: note.handID, verdict: hands[note.handID]?.label(for: note.verdict) ?? note.verdict,
                         note: clean(note.note))
            },
            nextSessionPlan: nextSessionPlan.map(clean))
    }

    private static let internalNames = [
        (name: "evNetBB", portuguese: "resultado ajustado por EV", english: "EV-adjusted result"),
        (name: "luckBB", portuguese: "saldo de sorte", english: "all-in luck"),
        (name: "netBB", portuguese: "resultado", english: "result"),
        (name: "evLossBB", portuguese: "EV perdido", english: "EV lost"),
    ]
}

extension CoachExport.KeyHand {
    /// Selo da mão, dado o que o app calculou e o que o coach respondeu.
    func label(for verdict: String) -> String {
        let mistake = HandAnalysis.Verdict.mistake.rawValue
        let mistakes = (decisions ?? []).filter { $0.verdict == mistake }
        // Erro de tamanho só existe com solver, então sempre tem o custo.
        let sizeMistakes = (decisions ?? []).compactMap(\.sizing).filter { $0.verdict == mistake }
        if mistakes.contains(where: { $0.severity != HandAnalysis.Severity.minor.rawValue })
            || sizeMistakes.contains(where: { HandAnalysis.Severity(evLossBB: $0.evLossBB ?? 0) != .minor }) { return "mistake" }
        let hasSmallMistake = !mistakes.isEmpty || !sizeMistakes.isEmpty || preflop?.verdict.isDeviation == true
        return hasSmallMistake && verdict == "good" ? "mistake" : verdict
    }
}
