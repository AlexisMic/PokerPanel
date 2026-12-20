import Foundation

/// Quando oferecer (ou gerar) a análise do coach de uma sessão. Puro e testável.
public enum SessionCoachPolicy {
    /// Mínimo de mãos para valer a análise (decisão do Alexis, 2026-12-20).
    public static let minimumHands = 100
    /// Só sessões recentes: a primeira importação do histórico não pode oferecer centenas de análises.
    public static let maximumAge: TimeInterval = 48 * 3600
    /// Limite de análises automáticas por dia (modo automático).
    public static let dailyAutoLimit = 3

    public struct Candidate: Hashable, Sendable {
        public let key: String
        public let end: Date
        public let hands: Int

        public init(key: String, end: Date, hands: Int) {
            self.key = key
            self.end = end
            self.hands = hands
        }
    }

    /// Encerrada = a última mão tem mais de `maxGap` (a mesma folga que separa sessões).
    public static func isClosed(end: Date, now: Date, maxGap: TimeInterval = SessionGrouping.defaultMaxGap) -> Bool {
        now.timeIntervalSince(end) > maxGap
    }

    /// A sessão a oferecer: a mais recente encerrada, com mãos suficientes, recente, sem análise e não dispensada.
    /// Só a mais recente: se ela foi analisada ou dispensada, as anteriores não voltam a ser oferecidas.
    public static func sessionToOffer(_ sessions: [Candidate], analyzed: Set<String>, dismissed: Set<String>,
                                      now: Date, maxGap: TimeInterval = SessionGrouping.defaultMaxGap) -> Candidate? {
        guard let latest = sessions.filter({ isClosed(end: $0.end, now: now, maxGap: maxGap) }).max(by: { $0.end < $1.end })
        else { return nil }
        guard latest.hands >= minimumHands,
              now.timeIntervalSince(latest.end) <= maximumAge,
              !analyzed.contains(latest.key),
              !dismissed.contains(latest.key) else { return nil }
        return latest
    }

    /// Modo automático: gera se há sessão a oferecer e o limite do dia não foi atingido.
    public static func shouldAutoAnalyze(autoRunsToday: Int) -> Bool { autoRunsToday < dailyAutoLimit }
}
