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
            _ = try await importer.recalculateFactsIfNeeded()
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
            let counts = try await importer.statCounts(from: range.lowerBound, to: range.upperBound)
            let sessions = try await importer.sessions(in: range)
            let months = try await importer.availableMonths()
            let total = try await importer.handCount()
            guard current == generation else { return }
            snapshot = DashboardSnapshot(counts: counts)
            self.sessions = sessions
            self.months = months
            totalHands = total
        } catch {
            errorMessage = "Falha ao carregar dados: \(error.localizedDescription)"
        }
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
