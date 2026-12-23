import CoreData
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
        didSet {
            if case .custom = period { lastCustomPeriod = period }
            if period != oldValue { Task { await refresh() } }
        }
    }
    /// Último período personalizado, para reabrir o seletor com as mesmas datas.
    private(set) var lastCustomPeriod: ReportPeriod?
    /// Sessão mais recente da biblioteca: define o dia de `.lastPlayedDay`.
    private(set) var lastSession: ClosedRange<Date>?
    /// Intervalo do período escolhido, já resolvido contra a última sessão.
    var periodRange: ClosedRange<Date> { period.range(lastSession: lastSession) }
    /// Limite escolhido; `nil` = todos. Vale para tudo que segue o período; o Perfil ignora os dois.
    var stakeFilter: Stake? {
        didSet { if stakeFilter != oldValue { Task { await refresh() } } }
    }
    /// Limites da biblioteca. O filtro só aparece com mais de um.
    private(set) var stakes: [Stake] = []
    /// Período e limite do recorte na tela ("Este mês · NL25").
    var scopeTitle: String {
        guard let stakeFilter else { return periodTitle }
        return "\(periodTitle) · \(stakeFilter.name)"
    }
    /// Título do período; "Último dia jogado" mostra também a data, para não parecer "hoje".
    var periodTitle: String {
        guard period == .lastPlayedDay, let lastSession else { return period.title }
        return "\(period.title) · \(lastSession.lowerBound.formatted(.dateTime.day().month(.abbreviated)))"
    }
    var isPickingCustomPeriod = false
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
    /// `false` até o primeiro `refresh()` terminar: a UI mostra "Carregando…" em vez de biblioteca vazia.
    private(set) var hasLoadedLibrary = false
    /// Perfil do Hero (últimas 10 mil mãos e histórico). Não segue o filtro de período.
    private(set) var profileData: ProfileData?
    private(set) var isLoading = false
    private(set) var importProgress: ImportProgress?
    var lastReport: ImportReport?
    var isPickingFiles = false
    var errorMessage: String?

    var isImporting: Bool { importProgress != nil }
    /// Só no iOS: ajustes abrem numa sheet (no Mac é a cena `Settings`).
    var isShowingSettings = false

    // MARK: iCloud

    static let syncKey = "iCloudSyncEnabled"

    enum SyncStatus: Equatable {
        case off
        case active(lastChange: Date?)
        case failed(String)
        case restartNeeded(enabling: Bool)

        var text: String {
            switch self {
            case .off: String(localized: "Off. Hands stay on this device only.")
            case .active(nil): String(localized: "On. Waiting for changes from other devices.")
            case let .active(date?): String(localized: "On. Last change received at \(date.formatted(date: .omitted, time: .shortened)).")
            case let .failed(message): message
            case .restartNeeded(true): String(localized: "Will turn on the next time the app opens.")
            case .restartNeeded(false): String(localized: "Will turn off the next time the app opens.")
            }
        }

        var systemImage: String {
            switch self {
            case .off: "icloud.slash"
            case .active: "checkmark.icloud"
            case .failed: "exclamationmark.icloud"
            case .restartNeeded: "arrow.clockwise.icloud"
            }
        }

        var isError: Bool { if case .failed = self { true } else { false } }
    }

    /// O que o usuário escolheu (vale no próximo início). O container atual não muda em runtime.
    var syncRequested: Bool {
        didSet { UserDefaults.standard.set(syncRequested, forKey: Self.syncKey) }
    }
    /// O container atual foi aberto com CloudKit.
    let syncActive: Bool
    private let syncError: String?
    private(set) var lastRemoteChange: Date?
    private var remoteObserver: (any NSObjectProtocol)?
    private var remoteRefreshTask: Task<Void, Never>?

    var syncStatus: SyncStatus {
        if syncActive { return syncRequested ? .active(lastChange: lastRemoteChange) : .restartNeeded(enabling: false) }
        if syncRequested { return syncError.map(SyncStatus.failed) ?? .restartNeeded(enabling: true) }
        return .off
    }

    init(container: ModelContainer, syncActive: Bool = false, syncError: String? = nil) {
        self.container = container
        self.syncActive = syncActive
        self.syncError = syncError
        syncRequested = UserDefaults.standard.bool(forKey: Self.syncKey)
    }

    /// O CloudKit grava no store por baixo do SwiftData e avisa com `NSPersistentStoreRemoteChange`.
    /// Várias notificações chegam em rajada durante a sincronização inicial: espera 3 s de silêncio.
    private func observeRemoteChanges() {
        guard remoteObserver == nil else { return }
        remoteObserver = NotificationCenter.default.addObserver(
            forName: .NSPersistentStoreRemoteChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.remoteChangeArrived() }
        }
    }

    private func remoteChangeArrived() {
        remoteRefreshTask?.cancel()
        remoteRefreshTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            await self?.applyRemoteChanges()
        }
    }

    /// Deduplica (dois aparelhos podem ter importado o mesmo arquivo antes de sincronizar) e recarrega a UI.
    func applyRemoteChanges() async {
        // Uma importação local em andamento chama `refresh()` no fim; depois dela, tenta de novo.
        guard !isImporting else { return remoteChangeArrived() }
        do {
            _ = try await sharedImporter().deduplicate()
            lastRemoteChange = .now
            await loadCoachReports()
        } catch {
            errorMessage = String(localized: "Failed to apply iCloud data: \(error.localizedDescription)")
        }
        await refresh()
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
            try await importer.backfillRecordUUIDs()
            if syncActive {
                observeRemoteChanges()
                try await importer.deduplicate()
            }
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
            errorMessage = String(localized: "Failed to recalculate stats: \(error.localizedDescription)")
        }
        do {
            _ = try await sharedImporter().migrateLegacyReports()
        } catch {
            errorMessage = String(localized: "Couldn't move old coach reports: \(error.localizedDescription)")
        }
        await loadCoachReports()
        await refresh()
        #if os(macOS)
        resumeAutoImport()
        #endif
    }

    func importFiles(_ urls: [URL]) async {
        guard let report = await runImport(urls) else { return }
        lastReport = report
        await refresh()
    }

    /// Importa mostrando a barra de progresso. `nil` se já havia importação rodando ou se falhou.
    private func runImport(_ urls: [URL]) async -> ImportReport? {
        guard !isImporting, !urls.isEmpty else { return nil }
        importProgress = ImportProgress()
        defer { importProgress = nil }
        do {
            return try await sharedImporter().importFiles(at: urls) { [weak self] done, total in
                Task { @MainActor in
                    self?.importProgress = ImportProgress(done: done, total: total)
                }
            }
        } catch {
            errorMessage = String(localized: "Import failed: \(error.localizedDescription)")
            return nil
        }
    }

    // MARK: Importação automática

    /// Pasta vigiada (escolhida uma vez; o bookmark mantém o acesso do sandbox entre aberturas).
    private(set) var autoImportFolder: URL?
    private(set) var autoImportStatus: String?
    private var folderWatcher: FolderWatcher?
    private var autoScanTask: Task<Void, Never>?
    /// Carimbos dos arquivos já importados nesta execução. No primeiro scan está vazio: todos os arquivos
    /// passam pelo importer, que pula pelo SHA-256 os já conhecidos (572 arquivos levam ~1 s).
    private var importedStamps: [URL: FileStamp] = [:]
    /// Espera depois do último evento da pasta: o PokerCraft pode ainda estar gravando o arquivo.
    var autoImportDebounce: Duration = .seconds(5)

    func resumeAutoImport() {
        do {
            if let url = try FolderBookmark.resolve() { beginWatching(url) }
        } catch {
            autoImportStatus = String(localized: "Couldn't reopen the folder. Choose it again in Settings.")
        }
    }

    /// Chamado com a pasta escolhida no seletor (a URL já vem com escopo de segurança).
    func setAutoImportFolder(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            try FolderBookmark.save(url)
            let resolved = try FolderBookmark.resolve() ?? url
            beginWatching(resolved)
        } catch {
            errorMessage = String(localized: "Couldn't save access to the folder: \(error.localizedDescription)")
        }
    }

    func stopAutoImport() {
        endWatching()
        FolderBookmark.clear()
        autoImportStatus = nil
    }

    private func beginWatching(_ url: URL) {
        endWatching()
        // Fica aberto enquanto vigia; `endWatching()` fecha.
        _ = url.startAccessingSecurityScopedResource()
        autoImportFolder = url
        autoImportStatus = String(localized: "Watching the folder")
        folderWatcher = FolderWatcher(url: url) { [weak self] in self?.scheduleAutoScan() }
        scheduleAutoScan(after: .zero)
    }

    private func endWatching() {
        folderWatcher?.stop()
        folderWatcher = nil
        autoScanTask?.cancel()
        autoScanTask = nil
        autoImportFolder?.stopAccessingSecurityScopedResource()
        autoImportFolder = nil
        importedStamps = [:]
    }

    private func scheduleAutoScan(after delay: Duration? = nil) {
        autoScanTask?.cancel()
        let wait = delay ?? autoImportDebounce
        autoScanTask = Task { [weak self] in
            try? await Task.sleep(for: wait)
            guard !Task.isCancelled else { return }
            await self?.autoScan()
        }
    }

    /// Importa os arquivos novos ou alterados da pasta vigiada. Sem relatório em sheet: só o status.
    func autoScan() async {
        guard let folder = autoImportFolder else { return }
        guard !isImporting else { return scheduleAutoScan() }
        let current = await Task.detached { FolderScanner.scan(folder) }.value
        let changed = FolderScanner.changed(previous: importedStamps, current: current)
        let time = Date.now.formatted(date: .omitted, time: .shortened)
        guard !changed.isEmpty else {
            autoImportStatus = String(localized: "Watching the folder · checked at \(time)")
            // Sem mãos novas a sessão pode ter acabado de "fechar" (30 min desde a última mão).
            updateSessionOffer()
            return
        }
        guard let report = await runImport(changed) else { return }
        // Só os arquivos lidos com sucesso ficam marcados; os ilegíveis voltam a ser tentados.
        let unreadable = Set(report.unreadableFiles)
        for url in changed where !unreadable.contains(url.lastPathComponent) {
            importedStamps[url] = current[url]
        }
        if report.inserted > 0 {
            autoImportStatus = String(localized: "\(report.inserted) new hands at \(time)")
            await refresh()
        } else {
            autoImportStatus = String(localized: "Watching the folder · checked at \(time)")
        }
    }

    func refresh() async {
        generation += 1
        let current = generation
        isLoading = true
        defer { if current == generation { isLoading = false } }
        do {
            let importer = await sharedImporter()
            let stakes = try await importer.availableStakes()
            guard current == generation else { return }
            self.stakes = stakes
            // O limite escolhido saiu da biblioteca: volta para todos (o `didSet` recarrega).
            if let stakeFilter, !stakes.contains(stakeFilter) {
                self.stakeFilter = nil
                return
            }
            let stake = stakeFilter
            // Antes do intervalo: uma importação nova ou outro limite podem mudar qual é o último dia jogado.
            let lastSession = try await importer.lastSessionSpan(stake: stake)
            guard current == generation else { return }
            self.lastSession = lastSession
            let range = periodRange
            let dashboard = try await importer.dashboard(in: range, stake: stake)
            let sessions = try await importer.sessions(in: range, stake: stake)
            let months = try await importer.availableMonths()
            let total = try await importer.handCount()
            let profile = try await importer.profile()
            guard current == generation else { return }
            profileData = profile
            snapshot = DashboardSnapshot(countsByStake: dashboard.countsByStake)
            curve = dashboard.curve
            self.sessions = sessions
            self.months = months
            totalHands = total
        } catch {
            errorMessage = String(localized: "Failed to load data: \(error.localizedDescription)")
        }
        // Também no erro: senão a tela ficaria presa no "Carregando…" (o alerta já explica a falha).
        if current == generation { hasLoadedLibrary = true }
        updateSessionOffer()
        await loadHands()
    }

    private var handsGeneration = 0

    func loadHands() async {
        handsGeneration += 1
        let current = handsGeneration
        let range = periodRange
        let filter = handFilter
        do {
            let result = try await sharedImporter().hands(in: range, stake: stakeFilter, filter: filter)
            guard current == handsGeneration else { return }
            handRows = result.rows
            handTotal = result.total
        } catch {
            errorMessage = String(localized: "Failed to load hands: \(error.localizedDescription)")
        }
    }

    // MARK: Coach

    private let advisor = AdvisorClient()
    private(set) var coachReports: [CoachReport] = []
    /// Caracteres recebidos da resposta em andamento; `nil` quando não há análise rodando.
    private(set) var coachProgress: Int?
    private(set) var hasAPIKey = KeychainStore.load() != nil
    var isAdvising: Bool { coachProgress != nil }
    var coachSuggestions: CoachSuggestions { 
        CoachSuggestions(reports: coachReports, current: profileData?.recentCounts,
                         reference: profileData?.recentReference ?? .standard)
    }

    /// Relatórios vêm do store (sincronizam pelo iCloud quando o sync está ligado).
    func loadCoachReports() async {
        do {
            coachReports = try await sharedImporter().coachReports()
            didLoadCoachReports = true
            updateSessionOffer()
        } catch {
            errorMessage = String(localized: "Couldn't load coach reports: \(error.localizedDescription)")
        }
    }

    func saveAPIKey(_ key: String) {
        do {
            try KeychainStore.save(key)
            hasAPIKey = true
        } catch {
            errorMessage = String(localized: "Couldn't save the key: \(error.localizedDescription)")
        }
    }

    func removeAPIKey() {
        KeychainStore.delete()
        hasAPIKey = false
    }

    /// Monta o export do período selecionado (stats, posições, EV e mãos-chave), com o perfil do Hero
    /// (últimas 10 mil mãos) e os leaks da análise anterior para o coach acompanhar a evolução.
    func buildCoachExport() async throws -> CoachExport {
        try await buildCoachExport(range: periodRange, stake: stakeFilter, label: scopeTitle, scope: .period)
    }

    /// Export de uma sessão: o mesmo recorte, nos horários da sessão.
    func buildCoachExport(for session: SessionSummary) async throws -> CoachExport {
        try await buildCoachExport(
            range: session.start...session.end, stake: nil, label: Self.sessionLabel(session),
            scope: .session(start: session.start, end: session.end, hands: session.handCount, tables: session.tables.count)
        )
    }

    private func buildCoachExport(range: ClosedRange<Date>, stake: Stake?, label: String,
                                  scope: CoachExport.Scope) async throws -> CoachExport {
        let importer = await sharedImporter()
        let dashboard = try await importer.dashboard(in: range, stake: stake)
        let sessions = try await importer.sessions(in: range, stake: stake)
        let keyHands = try await importer.coachKeyHands(in: range, stake: stake)
        // O coach recebe a leitura do solver: a mesma do replayer, para os dois nunca se contradizerem.
        var analyses: [String: HandAnalysis] = [:]
        for hand in keyHands {
            try Task.checkCancellation()
            analyses[hand.handID] = await analysis(for: hand)
        }
        let profile = try await importer.profile().profile
        let previous = coachReports.first.map {
            CoachExport.PreviousLeak.from(advice: $0.advice, export: $0.export, date: $0.createdAt)
        } ?? []
        let start = sessions.first?.start ?? range.lowerBound
        let end = sessions.last?.end ?? range.upperBound
        return CoachExport(snapshot: DashboardSnapshot(countsByStake: dashboard.countsByStake), sessions: sessions.count,
                           period: label, start: start, end: end, keyHands: keyHands,
                           profile: profile.recentType.type == .unknown ? nil : profile, previousLeaks: previous,
                           scope: scope, analyses: analyses)
    }

    static func sessionLabel(_ session: SessionSummary) -> String {
        let date = session.start.formatted(.dateTime.day().month(.abbreviated).hour().minute())
        return String(localized: "Session \(date)", comment: "Coach report title for one session, with its start date and time")
    }

    func requestAdvice() async {
        await runAdvice(label: scopeTitle, sessionKey: nil) { try await self.buildCoachExport() }
    }

    // MARK: Consentimento

    /// Aceite para enviar dados ao coach, salvo só neste aparelho.
    private(set) var coachConsent: CoachConsent? = CoachConsent.load(from: .standard)
    var hasCoachConsent: Bool { CoachConsent.allowsSending(coachConsent) }
    /// Análise pedida sem consentimento: abre a tela de consentimento e roda se o usuário aceitar.
    var pendingConsent: CoachConsentRequest?

    /// Grava o aceite e roda a análise que estava esperando, se houver.
    func acceptCoachConsent() async {
        let consent = CoachConsent(acceptedAt: .now)
        consent.save(to: .standard)
        coachConsent = consent
        guard let request = pendingConsent else { return }
        pendingConsent = nil
        await runAdvice(label: request.label, sessionKey: request.sessionKey, export: request.export)
        if request.sessionKey != nil { updateSessionOffer() }
    }

    func declineCoachConsent() {
        pendingConsent = nil
    }

    /// Revoga o aceite. A próxima análise volta a pedir; a análise automática desliga.
    func revokeCoachConsent() {
        CoachConsent.revoke(in: .standard)
        coachConsent = nil
        autoAnalyzeSessions = false
    }

    func analyzeSession(_ session: SessionSummary) async {
        await runAdvice(label: Self.sessionLabel(session), sessionKey: session.key) {
            try await self.buildCoachExport(for: session)
        }
        updateSessionOffer()
    }

    /// - Parameter automatic: análise que o usuário não pediu agora (modo automático do Mac). Sem consentimento
    ///   ela não roda e não abre a tela de consentimento.
    /// - Returns: o relatório salvo, ou `nil` se falhou (erro já mostrado) ou se ficou esperando o consentimento.
    @discardableResult
    private func runAdvice(label: String, sessionKey: String?, automatic: Bool = false,
                           export build: @escaping @MainActor () async throws -> CoachExport) async -> CoachReport? {
        guard !isAdvising else { return nil }
        // Único ponto de envio para a Anthropic: o consentimento (App Store 5.1.2(i)) é checado aqui.
        guard hasCoachConsent else {
            if !automatic { pendingConsent = CoachConsentRequest(label: label, sessionKey: sessionKey, export: build) }
            return nil
        }
        coachProgress = 0
        defer { coachProgress = nil }
        do {
            let export = try await build()
            guard export.results.hands > 0 else {
                errorMessage = String(localized: "There are no hands in the selected period.")
                return nil
            }
            let outcome = try await advisor.advise(exportJSON: export.jsonString(), apiKey: KeychainStore.load()) { [weak self] chars in
                Task { @MainActor in
                    if self?.coachProgress != nil { self?.coachProgress = chars }
                }
            }
            let report = CoachReport(id: UUID(), createdAt: .now, periodLabel: label, export: export,
                                     advice: outcome.advice.aligned(with: export, language: .current), costUSD: outcome.usage.estimatedCostUSD, sessionKey: sessionKey,
                                     coachVersion: SessionReanalysis.currentCoachVersion)
            try await sharedImporter().saveCoachReport(report)
            coachReports.insert(report, at: 0)
            return report
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    // MARK: Análise por sessão

    /// Sessão recém-encerrada que o app oferece para analisar (só no Mac, para não pagar duas vezes com o iCloud).
    private(set) var sessionOffer: SessionSummary?
    private static let dismissedSessionsKey = "dismissedSessionCoach"
    private static let autoRunsKey = "autoSessionCoachRuns"
    static let autoAnalyzeKey = "autoAnalyzeSessions"

    /// Gera a análise sozinho quando uma sessão termina (desligado por padrão; limite diário).
    var autoAnalyzeSessions: Bool = UserDefaults.standard.bool(forKey: AppModel.autoAnalyzeKey) {
        didSet {
            UserDefaults.standard.set(autoAnalyzeSessions, forKey: Self.autoAnalyzeKey)
            #if os(macOS)
            if autoAnalyzeSessions { SessionNotifier.requestAuthorization() }
            #endif
        }
    }

    var analyzedSessionKeys: Set<String> { Set(coachReports.compactMap(\.sessionKey)) }

    func report(for session: SessionSummary) -> CoachReport? {
        coachReports.first { $0.sessionKey == session.key }
    }

    /// Por que a análise da sessão pode ser refeita; `nil` = sem análise ou nada mudou desde ela.
    func reanalysisReason(for session: SessionSummary) -> SessionReanalysis.Reason? {
        guard let report = report(for: session) else { return nil }
        return SessionReanalysis.reason(analyzedHands: report.export.results.hands, currentHands: session.handCount,
                                        reportVersion: report.effectiveCoachVersion)
    }

    /// Stats e mãos de uma sessão, para a tela da sessão.
    func sessionDetail(for session: SessionSummary) async -> SessionDetailData? {
        do {
            let importer = await sharedImporter()
            let dashboard = try await importer.dashboard(in: session.start...session.end)
            let hands = try await importer.sessionHands(session)
            return SessionDetailData(snapshot: DashboardSnapshot(countsByStake: dashboard.countsByStake), hands: hands)
        } catch {
            errorMessage = String(localized: "Failed to load hands: \(error.localizedDescription)")
            return nil
        }
    }

    func dismissSessionOffer() {
        guard let key = sessionOffer?.key else { return }
        var dismissed = Set(UserDefaults.standard.stringArray(forKey: Self.dismissedSessionsKey) ?? [])
        dismissed.insert(key)
        // Só as mais recentes importam: guarda as últimas 50.
        UserDefaults.standard.set(Array(dismissed.sorted().suffix(50)), forKey: Self.dismissedSessionsKey)
        sessionOffer = nil
    }

    /// Recalcula a oferta (e, no modo automático, gera a análise). Chamado depois de importar, de mudanças
    /// do iCloud, de carregar relatórios e a cada checagem do auto-import (a sessão fecha 30 min depois da última mão).
    func updateSessionOffer() {
        #if os(macOS)
        Task { await refreshSessionOffer() }
        #endif
    }

    #if os(macOS)
    private func refreshSessionOffer() async {
        guard let all = try? await sharedImporter().sessions() else { return }
        let candidates = all.map { SessionCoachPolicy.Candidate(key: $0.key, end: $0.end, hands: $0.handCount) }
        let dismissed = Set(UserDefaults.standard.stringArray(forKey: Self.dismissedSessionsKey) ?? [])
        let chosen = SessionCoachPolicy.sessionToOffer(candidates, analyzed: analyzedSessionKeys, dismissed: dismissed, now: .now)
        let session = chosen.flatMap { candidate in all.first { $0.key == candidate.key } }
        sessionOffer = hasAPIKey ? session : nil
        guard let session, hasAPIKey, hasCoachConsent, autoAnalyzeSessions, !isAdvising,
              SessionCoachPolicy.shouldAutoAnalyze(autoRunsToday: autoRunsToday()) else { return }
        registerAutoRun()
        let label = Self.sessionLabel(session)
        let report = await runAdvice(label: label, sessionKey: session.key, automatic: true) {
            try await self.buildCoachExport(for: session)
        }
        sessionOffer = nil
        if let report { SessionNotifier.post(sessionLabel: label, summary: report.advice.summary) }
    }

    private func autoRunsToday() -> Int {
        let runs = UserDefaults.standard.dictionary(forKey: Self.autoRunsKey) as? [String: Int] ?? [:]
        return runs[Self.dayKey(.now)] ?? 0
    }

    private func registerAutoRun() {
        let today = Self.dayKey(.now)
        var runs = UserDefaults.standard.dictionary(forKey: Self.autoRunsKey) as? [String: Int] ?? [:]
        runs = runs.filter { $0.key == today } // só o dia atual interessa
        runs[today, default: 0] += 1
        UserDefaults.standard.set(runs, forKey: Self.autoRunsKey)
    }

    private static func dayKey(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
    }
    #endif

    func deleteReport(_ report: CoachReport) {
        coachReports.removeAll { $0.id == report.id }
        Task {
            do {
                try await sharedImporter().deleteCoachReport(id: report.id)
            } catch {
                errorMessage = String(localized: "Couldn't delete the report: \(error.localizedDescription)")
                await loadCoachReports()
            }
        }
    }

    private struct AnalysisKey: Hashable {
        let handID: String
        let whatIf: WhatIf
    }

    /// Análises já calculadas no replayer, por mão e hipótese. Fora da observação: preencher não re-renderiza ninguém.
    @ObservationIgnored private var analysisCache: [AnalysisKey: HandAnalysis] = [:]
    /// Se os relatórios do coach já foram carregados pelo menos uma vez (o replayer não recarrega em loop).
    @ObservationIgnored private(set) var didLoadCoachReports = false

    /// Análise local da mão (em background na primeira vez, depois do cache). Sem `whatIf` é a oficial.
    func analysis(for hand: ParsedHand, whatIf: WhatIf = WhatIf()) async -> HandAnalysis {
        let key = AnalysisKey(handID: hand.handID, whatIf: whatIf)
        if let cached = analysisCache[key] { return cached }
        let work = Task.detached(priority: .userInitiated) { HandAnalysis(hand: hand, whatIf: whatIf) }
        // Trocar de mão cancela o solver da anterior, que usa todos os núcleos por alguns segundos.
        let computed = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
        // Cancelada no meio: a solução não convergiu e não pode ir para o cache.
        guard !Task.isCancelled else { return computed }
        if analysisCache.count > 200 { analysisCache.removeAll() }
        analysisCache[key] = computed
        return computed
    }

    /// Gravação em andamento do perfil dos oponentes: a próxima e a leitura esperam por ela, para manter a ordem.
    @ObservationIgnored private var villainStylesSave: Task<Void, Never>?

    /// Perfil dos oponentes salvo na mão. `nil` se não deu para ler (a tela não deixa sobrescrever às cegas).
    func villainStyles(for handID: String) async -> [String: VillainStyle]? {
        await villainStylesSave?.value
        do {
            return try await sharedImporter().villainStyles(handID: handID)
        } catch {
            errorMessage = String(localized: "Couldn't load the opponents' profile: \(error.localizedDescription)")
            return nil
        }
    }

    func saveVillainStyles(_ styles: [String: VillainStyle], for handID: String) {
        let previous = villainStylesSave
        villainStylesSave = Task {
            await previous?.value
            do {
                try await sharedImporter().saveVillainStyles(styles, handID: handID)
            } catch {
                errorMessage = String(localized: "Couldn't save the opponents' profile: \(error.localizedDescription)")
            }
        }
    }

    /// Replayer e texto bruto da mão.
    func replay(for id: String) async -> (replay: HandReplay, rawText: String, hand: ParsedHand)? {
        guard let hand = try? await sharedImporter().parsedHand(id: id) else { return nil }
        return (HandReplay(hand: hand), hand.rawText, hand)
    }
}

extension ReportPeriod {
    var title: String {
        switch self {
        case .all: String(localized: "All time")
        case .lastPlayedDay: String(localized: "Last day played")
        case .last7Days: String(localized: "Last 7 days")
        case .last30Days: String(localized: "Last 30 days")
        case .thisMonth: String(localized: "This month")
        case .thisYear: String(localized: "This year")
        case let .month(year, month):
            Calendar.current.date(from: DateComponents(year: year, month: month))
                .map { $0.formatted(.dateTime.month(.wide).year()) } ?? id
        case let .custom(from, to):
            Self.customTitle(from, to)
        }
    }

    private static func customTitle(_ from: CalendarDay, _ to: CalendarDay) -> String {
        let (first, last) = from <= to ? (from, to) : (to, from)
        let style = Date.FormatStyle.dateTime.day().month(.abbreviated).year()
        return first == last
            ? first.date().formatted(style)
            : "\(first.date().formatted(style)) – \(last.date().formatted(style))"
    }

    static let presets: [ReportPeriod] = [.lastPlayedDay, .last7Days, .last30Days, .thisMonth, .thisYear, .all]
}

struct SessionDetailData: Sendable {
    let snapshot: DashboardSnapshot
    /// Em ordem cronológica.
    let hands: [HandRow]
}

/// Análise que espera o consentimento do coach.
struct CoachConsentRequest: Identifiable {
    let id = UUID()
    let label: String
    let sessionKey: String?
    let export: @MainActor () async throws -> CoachExport
}
