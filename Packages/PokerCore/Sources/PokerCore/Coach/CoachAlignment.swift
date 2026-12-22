extension CoachAdvice {
    /// Resposta ajustada ao que o app calculou, antes de salvar:
    /// - mão com desvio pré-flop ou decisão `mistake` fica com o selo "mistake" (na avaliação v6 o texto apontava o
    ///   desvio e o selo dizia "good" ou "variance" em 2 de 160 notas);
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
                HandNote(handID: note.handID, verdict: hands[note.handID]?.hasMistake == true ? "mistake" : note.verdict,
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
    /// O app marcou erro em alguma decisão, inclusive na primeira do pré-flop.
    var hasMistake: Bool {
        preflop?.verdict.isDeviation == true || decisions?.contains { $0.verdict == HandAnalysis.Verdict.mistake.rawValue } == true
    }
}
