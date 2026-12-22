import Foundation

/// Quando a análise de uma sessão pode ser refeita. Sem motivo, o botão fica desligado: refazer a mesma
/// análise com os mesmos dados só gasta (≈ US$0,24) e devolve outra amostra da mesma resposta. Puro e testável.
public enum SessionReanalysis {
    /// Versão do coach: prompt, schema da resposta, export e ranges. Suba quando uma mudança justificar
    /// pagar de novo pelas análises de sessão já feitas (o botão "Analisar de novo" volta a ligar em todas).
    /// 1 = schema 3 do export (ranges pré-flop), prompt e verificador de dezembro de 2026.
    /// 2 = schema 5 (leitura de cada decisão pelo solver e mão feita calculada).
    public static let currentCoachVersion = 2

    /// Primeira versão em que o coach recebe os vereditos do app. A nota de uma versão anterior pode contradizer a
    /// análise que o app mostra hoje, então ela não aparece ao lado dos vereditos.
    public static let firstVersionWithVerdicts = 2

    public enum Reason: Equatable, Sendable {
        /// Mãos importadas para a sessão depois da análise.
        case newHands(Int)
        /// A análise foi feita por uma versão anterior do coach.
        case coachUpdated
    }

    /// Versão de um relatório salvo. Os de antes deste campo valem 1 se o export já tinha os ranges (schema 3),
    /// senão 0 (análise antiga, sem ranges).
    public static func coachVersion(stored: Int?, exportSchema: Int) -> Int {
        stored ?? (exportSchema >= 3 ? 1 : 0)
    }

    /// Mãos novas têm precedência: dizem mais do que "coach atualizado".
    public static func reason(analyzedHands: Int, currentHands: Int, reportVersion: Int,
                              currentVersion: Int = currentCoachVersion) -> Reason? {
        if currentHands > analyzedHands { return .newHands(currentHands - analyzedHands) }
        if reportVersion < currentVersion { return .coachUpdated }
        return nil
    }
}
