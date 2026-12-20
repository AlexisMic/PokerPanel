import Foundation
import PokerCore

/// "Sugestões principais" da aba Perfil, tiradas dos relatórios do coach já salvos. Puro e testável.
struct CoachSuggestions: Equatable, Sendable {
    struct Recurring: Equatable, Sendable, Identifiable {
        let leak: CoachAdvice.Leak
        /// Em quantas das últimas análises o leak apareceu.
        let occurrences: Int
        var id: String { leak.title }
    }

    /// Análise mais recente.
    let latest: CoachReport?
    /// Leaks P1 e P2 da análise mais recente, por prioridade.
    let topLeaks: [CoachAdvice.Leak]
    let plan: [String]
    /// Leaks que aparecem em pelo menos `minimumOccurrences` das últimas `window` análises.
    let recurring: [Recurring]

    static let window = 5
    static let minimumOccurrences = 2

    init(reports: [CoachReport]) {
        let recent = reports.sorted { $0.createdAt > $1.createdAt }.prefix(Self.window)
        latest = recent.first
        topLeaks = (latest?.advice.leaks ?? []).filter { $0.priority <= 2 }.sorted { $0.priority < $1.priority }
        plan = latest?.advice.nextSessionPlan ?? []

        // Sem taxonomia fixa ainda (fase 3): agrupa por título normalizado. Fica a versão mais recente do leak.
        var groups: [String: (leak: CoachAdvice.Leak, count: Int)] = [:]
        var order: [String] = []
        for report in recent {
            for key in Set(report.advice.leaks.map { Self.normalize($0.title) }) {
                guard let leak = report.advice.leaks.first(where: { Self.normalize($0.title) == key }) else { continue }
                if let existing = groups[key] {
                    groups[key] = (existing.leak, existing.count + 1)
                } else {
                    groups[key] = (leak, 1)
                    order.append(key)
                }
            }
        }
        recurring = order.compactMap { key in
            guard let group = groups[key], group.count >= Self.minimumOccurrences else { return nil }
            return Recurring(leak: group.leak, occurrences: group.count)
        }
        .sorted { ($0.occurrences, -$0.leak.priority) > ($1.occurrences, -$1.leak.priority) }
    }

    /// Minúsculas, sem acentos nem pontuação: "Fold to 3-bet alto!" e "fold to 3bet alto" viram a mesma chave.
    static func normalize(_ title: String) -> String {
        title.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .filter { $0.isLetter || $0.isNumber }
    }
}
