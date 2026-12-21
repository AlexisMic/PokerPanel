import Testing
@testable import PokerCore

@Suite("Reanalisar sessão")
struct SessionReanalysisTests {
    @Test func semMotivoNaoReanalisa() {
        #expect(SessionReanalysis.reason(analyzedHands: 300, currentHands: 300, reportVersion: 1, currentVersion: 1) == nil)
        // Menos mãos que na análise (mão removida na deduplicação do iCloud): também não é motivo.
        #expect(SessionReanalysis.reason(analyzedHands: 300, currentHands: 298, reportVersion: 1, currentVersion: 1) == nil)
    }

    @Test func maosNovas() {
        #expect(SessionReanalysis.reason(analyzedHands: 300, currentHands: 342, reportVersion: 1, currentVersion: 1) == .newHands(42))
        // Mãos novas e coach novo: as mãos aparecem no botão.
        #expect(SessionReanalysis.reason(analyzedHands: 300, currentHands: 301, reportVersion: 0, currentVersion: 1) == .newHands(1))
    }

    @Test func coachAtualizado() {
        #expect(SessionReanalysis.reason(analyzedHands: 300, currentHands: 300, reportVersion: 1, currentVersion: 2) == .coachUpdated)
    }

    @Test func versaoDeRelatoriosAntigos() {
        #expect(SessionReanalysis.coachVersion(stored: nil, exportSchema: 2) == 0)
        #expect(SessionReanalysis.coachVersion(stored: nil, exportSchema: 3) == 1)
        #expect(SessionReanalysis.coachVersion(stored: 4, exportSchema: 3) == 4)
        // Relatório antigo (schema 2) com a versão atual: o coach mudou desde então.
        let old = SessionReanalysis.coachVersion(stored: nil, exportSchema: 2)
        #expect(SessionReanalysis.reason(analyzedHands: 10, currentHands: 10, reportVersion: old) == .coachUpdated)
    }
}
