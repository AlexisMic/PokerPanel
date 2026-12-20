import Foundation
import Observation
import PokerCore
import SwiftData

/// Estado da UI. Toda leitura e escrita no banco passa pelo `HandImporter` (fora da main thread);
/// a UI só recebe valores `Sendable`.
@MainActor
@Observable
final class AppModel {
    struct ImportProgress: Equatable {
        var done = 0
        var total = 0
        var fraction: Double { total > 0 ? Double(done) / Double(total) : 0 }
    }

    private let container: ModelContainer
    private var importer: HandImporter?
    /// Descarta resultados de `refresh()` que chegam fora de ordem.
    private var generation = 0

    var period: ReportPeriod = .all {
        didSet { if period != oldValue { Task { await refresh() } } }
    }
    private(set) var snapshot = DashboardSnapshot.empty
    private(set) var curve = ResultCurve(perHand: [])
    var handFilter = HandFilter() {
        didSet { if handFilter != oldValue { Task { await loadHands() } } }
    }
    private(set) var handRows: [HandRow] = []
    private(set) var handTotal = 0
    /// Mãos sendo recalculadas depois de uma mudança de versão dos facts.
    private(set) var recalculating: Int?
    private(set) var sessions: [SessionSummary] = []
    private(set) var months: [ReportPeriod] = []
    private(set) var totalHands = 0
    private(set) var isLoading = false
    private(set) var importProgress: ImportProgress?
    var lastReport: ImportReport?
    var isPickingFiles = false
    var errorMessage: String?

    var isImporting: Bool { importProgress != nil }

    init(container: ModelContainer) {
        self.container = container
    }

    /// Cria o importer fora do main actor (senão o `@ModelActor` pode rodar na main queue).
    private func sharedImporter() async -> HandImporter {
        if let importer { return importer }
        let container = container
        let created = await Task.detached { HandImporter(modelContainer: container) }.value
        importer = created
        return created
    }

    /// Fuso em que os horários do banco foram interpretados. Builds até o M4 usavam São Paulo.
    private static let timeZoneKey = "handTimeZoneID"

    func start() async {
        do {
            let importer = await sharedImporter()
            let stored = UserDefaults.standard.string(forKey: Self.timeZoneKey) ?? "America/Sao_Paulo"
            let current = TimeZone.current
            if stored != current.identifier {
                _ = try await importer.applyTimeZone(current)
                UserDefaults.standard.set(current.identifier, forKey: Self.timeZoneKey)
            }
            let stale = try await importer.staleFactsCount()
            if stale > 0 {
                recalculating = stale
                defer { recalculating = nil }
                _ = try await importer.recalculateFactsIfNeeded()
            }
        } catch {
            errorMessage = "Falha ao recalcular estatísticas: \(error.localizedDescription)"
        }
        await refresh()
    }

    func importFiles(_ urls: [URL]) async {
        guard !isImporting, !urls.isEmpty else { return }
        importProgress = ImportProgress()
        defer { importProgress = nil }
        do {
            let report = try await sharedImporter().importFiles(at: urls) { [weak self] done, total in
                Task { @MainActor in
                    self?.importProgress = ImportProgress(done: done, total: total)
                }
            }
            lastReport = report
        } catch {
            errorMessage = "Falha na importação: \(error.localizedDescription)"
        }
        await refresh()
    }

    func refresh() async {
        generation += 1
        let current = generation
        let range = period.range()
        isLoading = true
        defer { if current == generation { isLoading = false } }
        do {
            let importer = await sharedImporter()
            let dashboard = try await importer.dashboard(in: range)
            let sessions = try await importer.sessions(in: range)
            let months = try await importer.availableMonths()
            let total = try await importer.handCount()
            guard current == generation else { return }
            snapshot = DashboardSnapshot(counts: dashboard.counts)
            curve = dashboard.curve
            self.sessions = sessions
            self.months = months
            totalHands = total
        } catch {
            errorMessage = "Falha ao carregar dados: \(error.localizedDescription)"
        }
        await loadHands()
    }

    private var handsGeneration = 0

    func loadHands() async {
        handsGeneration += 1
        let current = handsGeneration
        let range = period.range()
        let filter = handFilter
        do {
            let result = try await sharedImporter().hands(in: range, filter: filter)
            guard current == handsGeneration else { return }
            handRows = result.rows
            handTotal = result.total
        } catch {
            errorMessage = "Falha ao carregar mãos: \(error.localizedDescription)"
        }
    }

    // MARK: Coach

    private let reportStore = CoachReportStore()
    private let advisor = AdvisorClient()
    private(set) var coachReports: [CoachReport] = []
    /// Caracteres recebidos da resposta em andamento; `nil` quando não há análise rodando.
    private(set) var coachProgress: Int?
    private(set) var hasAPIKey = KeychainStore.load() != nil
    var isAdvising: Bool { coachProgress != nil }

    func loadCoachReports() {
        coachReports = reportStore.loadAll()
    }

    func saveAPIKey(_ key: String) {
        do {
            try KeychainStore.save(key)
            hasAPIKey = true
        } catch {
            errorMessage = "Não foi possível salvar a chave: \(error.localizedDescription)"
        }
    }

    func removeAPIKey() {
        KeychainStore.delete()
        hasAPIKey = false
    }

    /// Monta o export do período selecionado (stats, posições, EV e mãos-chave).
    func buildCoachExport() async throws -> CoachExport {
        let importer = await sharedImporter()
        let range = period.range()
        let dashboard = try await importer.dashboard(in: range)
        let sessions = try await importer.sessions(in: range)
        let keyHands = try await importer.coachKeyHands(in: range)
        let start = sessions.last?.start ?? range.lowerBound
        let end = sessions.first?.end ?? range.upperBound
        return CoachExport(snapshot: DashboardSnapshot(counts: dashboard.counts), sessions: sessions.count,
                           period: period.title, start: start, end: end, keyHands: keyHands)
    }

    func requestAdvice() async {
        guard !isAdvising else { return }
        coachProgress = 0
        defer { coachProgress = nil }
        do {
            let export = try await buildCoachExport()
            guard export.results.hands > 0 else {
                errorMessage = "Não há mãos no período selecionado."
                return
            }
            let outcome = try await advisor.advise(exportJSON: export.jsonString(), apiKey: KeychainStore.load()) { [weak self] chars in
                Task { @MainActor in
                    if self?.coachProgress != nil { self?.coachProgress = chars }
                }
            }
            let report = CoachReport(id: UUID(), createdAt: .now, periodLabel: period.title, export: export,
                                     advice: outcome.advice, costUSD: outcome.usage.estimatedCostUSD)
            try reportStore.save(report)
            coachReports.insert(report, at: 0)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func deleteReport(_ report: CoachReport) {
        reportStore.delete(report)
        coachReports.removeAll { $0.id == report.id }
    }

    /// Replayer e texto bruto da mão.
    func replay(for id: String) async -> (replay: HandReplay, rawText: String)? {
        guard let hand = try? await sharedImporter().parsedHand(id: id) else { return nil }
        return (HandReplay(hand: hand), hand.rawText)
    }
}

extension ReportPeriod {
    var title: String {
        switch self {
        case .all: "Tudo"
        case .today: "Hoje"
        case .last7Days: "Últimos 7 dias"
        case .last30Days: "Últimos 30 dias"
        case .thisMonth: "Este mês"
        case .thisYear: "Este ano"
        case let .month(year, month):
            Calendar.current.date(from: DateComponents(year: year, month: month))
                .map { $0.formatted(.dateTime.month(.wide).year()) } ?? id
        }
    }

    static let presets: [ReportPeriod] = [.today, .last7Days, .last30Days, .thisMonth, .thisYear, .all]
}
