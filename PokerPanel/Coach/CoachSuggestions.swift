import Foundation
import PokerCore

/// "Sugestões principais" da aba Perfil, tiradas dos relatórios do coach já salvos. Puro e testável.
struct CoachSuggestions: Equatable, Sendable {
    /// Leak com a evolução da stat ligada a ele desde a análise em que apareceu.
    struct Item: Equatable, Sendable, Identifiable {
        let leak: CoachAdvice.Leak
        /// `nil` sem `leakKey` (relatórios antigos), para `other` ou sem números para comparar.
        let progress: LeakProgress?
        var id: String { leak.title }
    }

    struct Recurring: Equatable, Sendable, Identifiable {
        /// Versão mais recente do leak; o progresso conta desde a primeira vez que ele apareceu na janela.
        let item: Item
        /// Em quantas das últimas análises o leak apareceu.
        let occurrences: Int
        var leak: CoachAdvice.Leak { item.leak }
        var id: String { item.id }
    }

    /// Análise mais recente.
    let latest: CoachReport?
    /// Leaks P1 e P2 da análise mais recente, por prioridade.
    let topLeaks: [Item]
    let plan: [String]
    /// Leaks que aparecem em pelo menos `minimumOccurrences` das últimas `window` análises.
    let recurring: [Recurring]

    static let window = 5
    static let minimumOccurrences = 2

    /// - Parameter current: contadores de agora (janela recente do Perfil), para medir o progresso de cada leak.
    /// - Parameter reference: referência dos limites dessas mãos.
    init(reports: [CoachReport], current: StatCounts? = nil, reference: BenchmarkSet = .standard) {
        let recent = reports.sorted { $0.createdAt > $1.createdAt }.prefix(Self.window)
        latest = recent.first

        func item(_ leak: CoachAdvice.Leak, since report: CoachReport) -> Item {
            guard let key = leak.leakKey, let current else { return Item(leak: leak, progress: nil) }
            return Item(leak: leak, progress: LeakProgress.evaluate(key: key, then: report.export.value(for: key),
                                                                    thenTarget: report.export.target(for: key), current: current,
                                                                    reference: reference))
        }

        if let latest {
            topLeaks = Self.confirmedLeaks(of: latest).filter { $0.priority <= 2 }.sorted { $0.priority < $1.priority }
                .map { item($0, since: latest) }
        } else {
            topLeaks = []
        }
        plan = latest?.advice.nextSessionPlan ?? []

        // Agrupa pela taxonomia (`leakKey`); `other` e relatórios antigos caem para o título normalizado.
        var groups: [String: (leak: CoachAdvice.Leak, oldest: CoachReport, count: Int)] = [:]
        var order: [String] = []
        for report in recent {
            var seen: Set<String> = []
            for leak in Self.confirmedLeaks(of: report) {
                let key = Self.groupKey(leak)
                guard seen.insert(key).inserted else { continue }
                if let existing = groups[key] {
                    groups[key] = (existing.leak, report, existing.count + 1)
                } else {
                    groups[key] = (leak, report, 1)
                    order.append(key)
                }
            }
        }
        recurring = order.compactMap { key in
            guard let group = groups[key], group.count >= Self.minimumOccurrences else { return nil }
            return Recurring(item: item(group.leak, since: group.oldest), occurrences: group.count)
        }
        .sorted { ($0.occurrences, -$0.leak.priority) > ($1.occurrences, -$1.leak.priority) }
    }

    /// Leaks que o `CoachVerifier` não marcou como incertos: os incertos ficam fora das sugestões e da recorrência.
    static func confirmedLeaks(of report: CoachReport) -> [CoachAdvice.Leak] {
        let checks = CoachVerifier.verify(report.advice, export: report.export).leakChecks
        return zip(report.advice.leaks, checks).filter { !$0.1.isUncertain }.map(\.0)
    }

    static func groupKey(_ leak: CoachAdvice.Leak) -> String {
        if let key = leak.leakKey, key != .other { return "key:" + key.rawValue }
        return "title:" + normalize(leak.title)
    }

    /// Minúsculas, sem acentos nem pontuação: "Fold to 3-bet alto!" e "fold to 3bet alto" viram a mesma chave.
    static func normalize(_ title: String) -> String {
        title.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .filter { $0.isLetter || $0.isNumber }
    }
}
