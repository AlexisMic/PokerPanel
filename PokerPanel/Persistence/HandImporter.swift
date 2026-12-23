import CryptoKit
import Darwin
import Foundation
import PokerCore
import SwiftData

struct ImportReport: Sendable, Equatable {
    var files = 0
    var parsedHands = 0
    var inserted = 0
    var duplicates = 0
    var rejected = 0
    var withWarnings = 0
    /// Arquivos com SHA-256 já importado.
    var skippedFiles: [String] = []
    /// Arquivos que não deu para ler como UTF-8.
    var unreadableFiles: [String] = []
    /// Até 50 avisos de parser, para o relatório.
    var warningSamples: [String] = []
    /// Diagnóstico: a importação nunca deve rodar na main thread.
    var ranOnMainThread = false

    mutating func merge(_ other: ImportReport) {
        files += other.files
        parsedHands += other.parsedHands
        inserted += other.inserted
        duplicates += other.duplicates
        rejected += other.rejected
        withWarnings += other.withWarnings
        skippedFiles += other.skippedFiles
        unreadableFiles += other.unreadableFiles
        warningSamples = Array((warningSamples + other.warningSamples).prefix(50))
        ranOnMainThread = ranOnMainThread || other.ranOnMainThread
    }
}

/// Perfil do Hero pronto para a UI.
struct ProfileData: Sendable, Equatable {
    struct Month: Sendable, Equatable, Identifiable {
        let period: ReportPeriod
        let hands: Int
        /// `unknown` em meses com menos de `PlayerClassifier.minimumHandsForType` mãos.
        let type: PlayerType
        let evBBPer100: Double?
        var id: String { period.id }
    }

    let profile: PlayerProfile
    /// Contadores da janela recente (últimas `PlayerProfile.recentWindow` mãos): base do progresso dos leaks.
    let recentCounts: StatCounts
    /// Referência dos limites jogados na janela recente.
    let recentReference: BenchmarkSet
    /// Mais antigo primeiro.
    let months: [Month]
}

struct SessionSummary: Sendable, Hashable, Identifiable {
    var id: Date { start }
    /// Identificador estável da sessão (ID da primeira mão), usado para ligar a análise do coach.
    let key: String
    let start: Date
    let end: Date
    let handCount: Int
    let netCents: Int
    /// Soma do resultado de cada mão em big blinds da própria mão.
    let netBB: Double
    let tables: [String]
    /// Limites jogados, do menor para o maior.
    let stakes: [Stake]
}

/// Contadores de um recorte separados por limite, e a curva real vs EV.
struct DashboardData: Sendable {
    let countsByStake: [Stake: StatCounts]
    let curve: ResultCurve
    var counts: StatCounts { countsByStake.values.merged() }
}

/// Importação em background. Recebe e devolve só valores (`@Model` não é Sendable).
///
/// Aviso SwiftData: um `@ModelActor` criado a partir do main actor pode executar na main queue.
/// Crie-o fora do main actor (por exemplo dentro de `Task.detached`); `ImportReport.ranOnMainThread` confere.
extension GGParser {
    /// Parser do app: horários das mãos no fuso atual do Mac.
    static func local() -> GGParser { GGParser(options: .init(timeZone: .current)) }
}

@ModelActor
actor HandImporter {
    static let batchSize = 500

    private var knownIDs: Set<String>?
    /// Sessões derivadas das mãos (ordem cronológica). `nil` = recalcular na próxima consulta.
    private var sessionCache: [SessionSummary]?
    /// Perfil do Hero (não depende do período). Invalida junto com as sessões.
    private var profileCache: ProfileData?

    // MARK: Importação

    /// - Parameter progress: chamado depois de cada arquivo com (processados, total). Roda no executor do actor.
    func importFiles(
        at urls: [URL],
        parser: GGParser = .local(),
        progress: (@Sendable (Int, Int) -> Void)? = nil
    ) throws -> ImportReport {
        // Sandbox: o escopo vem nas URLs escolhidas (arquivo ou pasta). Para pasta, o acesso
        // precisa ficar aberto enquanto enumeramos e lemos os filhos.
        let scoped = urls.filter { $0.startAccessingSecurityScopedResource() }
        defer { scoped.forEach { $0.stopAccessingSecurityScopedResource() } }

        var report = ImportReport()
        let files = Self.expandTextFiles(urls)
        for (index, url) in files.enumerated() {
            defer { progress?(index + 1, files.count) }
            report.files += 1
            guard let data = Self.readCoordinated(url), let text = String(data: data, encoding: .utf8) else {
                report.unreadableFiles.append(url.lastPathComponent)
                continue
            }
            let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            var existing = FetchDescriptor<ImportBatch>(predicate: #Predicate { $0.fileSHA256 == hash })
            existing.fetchLimit = 1
            if try modelContext.fetchCount(existing) > 0 {
                report.skippedFiles.append(url.lastPathComponent)
                continue
            }
            var fileReport = try insertHands(from: text, parser: parser)
            fileReport.files = 0
            let batch = ImportBatch(fileName: url.lastPathComponent, fileSHA256: hash, importedAt: .now)
            batch.parsedHands = fileReport.parsedHands
            batch.newHands = fileReport.inserted
            batch.duplicates = fileReport.duplicates
            batch.rejected = fileReport.rejected
            batch.withWarnings = fileReport.withWarnings
            modelContext.insert(batch)
            report.merge(fileReport)
        }
        try modelContext.save()
        if report.inserted > 0 { try rebuildSessions() }
        return report
    }

    /// Importa um texto sem registrar `ImportBatch` (colar mãos, testes).
    func importText(_ text: String, parser: GGParser = .local()) throws -> ImportReport {
        var report = try insertHands(from: text, parser: parser)
        try modelContext.save()
        if report.inserted > 0 { try rebuildSessions() }
        report.files = 0
        return report
    }

    private func insertHands(from text: String, parser: GGParser) throws -> ImportReport {
        var report = ImportReport()
        report.ranOnMainThread = pthread_main_np() != 0
        var ids = try loadKnownIDs()
        let output = parser.parse(text)
        report.rejected = output.rejected.count
        report.parsedHands = output.hands.count

        var pending = 0
        for hand in output.hands {
            guard ids.insert(hand.handID).inserted else {
                report.duplicates += 1
                continue
            }
            if !hand.warnings.isEmpty {
                report.withWarnings += 1
                for warning in hand.warnings where report.warningSamples.count < 50 {
                    report.warningSamples.append("\(hand.handID): \(warning.localizedDescription)")
                }
            }
            modelContext.insert(HandRecord(hand: hand, facts: HandFacts.extract(from: hand)))
            report.inserted += 1
            pending += 1
            if pending >= Self.batchSize {
                try modelContext.save()
                pending = 0
            }
        }
        knownIDs = ids
        return report
    }

    private func loadKnownIDs() throws -> Set<String> {
        if let knownIDs { return knownIDs }
        var descriptor = FetchDescriptor<HandRecord>()
        descriptor.propertiesToFetch = [\.handID]
        let ids = Set(try modelContext.fetch(descriptor).map(\.handID))
        knownIDs = ids
        return ids
    }

    static func expandTextFiles(_ urls: [URL]) -> [URL] {
        urls.flatMap { url -> [URL] in
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else { return [] }
            guard isDirectory.boolValue else { return url.pathExtension.lowercased() == "txt" ? [url] : [] }
            // Sem `.skipsHiddenFiles`: no iOS, arquivo do iCloud Drive ainda não baixado aparece como ".nome.txt.icloud".
            guard let enumerator = FileManager.default.enumerator(
                at: url, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsPackageDescendants]
            ) else { return [] }
            var files = Set<URL>()
            while let item = enumerator.nextObject() as? URL {
                let isHidden = item.lastPathComponent.hasPrefix(".")
                if (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                    if isHidden { enumerator.skipDescendants() }
                    continue
                }
                if let real = materializedURL(item), real.pathExtension.lowercased() == "txt" { files.insert(real) }
            }
            return files.sorted { $0.path < $1.path }
        }
    }

    /// URL real de um item listado na pasta: placeholder do iCloud (".x.txt.icloud") vira "x.txt";
    /// outros arquivos ocultos são ignorados (`nil`).
    static func materializedURL(_ url: URL) -> URL? {
        let name = url.lastPathComponent
        guard name.hasPrefix(".") else { return url }
        let suffix = ".icloud"
        guard name.hasSuffix(suffix), name.count > suffix.count + 1 else { return nil }
        let real = String(name.dropFirst().dropLast(suffix.count))
        return url.deletingLastPathComponent().appendingPathComponent(real)
    }

    /// Leitura coordenada: se o arquivo está só no iCloud, o sistema baixa antes de entregar.
    static func readCoordinated(_ url: URL) -> Data? {
        var data: Data?
        var coordinationError: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { readURL in
            data = try? Data(contentsOf: readURL)
        }
        return data
    }

    // MARK: Sessões

    /// Recalcula as sessões (30 min de intervalo entre mãos de qualquer mesa). Sessão não é persistida:
    /// é dado derivado e, no CloudKit, duplicaria entre aparelhos.
    func rebuildSessions() throws {
        sessionCache = nil
        profileCache = nil
        _ = try allSessions()
    }

    private func allSessions() throws -> [SessionSummary] {
        if let sessionCache { return sessionCache }
        var descriptor = FetchDescriptor<HandRecord>(sortBy: [SortDescriptor(\.playedAt)])
        descriptor.propertiesToFetch = [\.handID, \.playedAt, \.heroNetCents, \.bigBlindCents, \.tableName]
        let hands = try modelContext.fetch(descriptor)
        let byID = Dictionary(hands.map { ($0.handID, (net: $0.heroNetCents, bb: $0.bigBlindCents, table: $0.tableName)) }, uniquingKeysWith: { first, _ in first })
        let sessions = SessionGrouping.group(hands.map { (id: $0.handID, playedAt: $0.playedAt) }).map { group in
            var net = 0, count = 0
            var netBB = 0.0
            var tables = Set<String>()
            var stakes = Set<Stake>()
            for id in group.handIDs {
                guard let hand = byID[id] else { continue }
                net += hand.net
                if hand.bb > 0 { netBB += Double(hand.net) / Double(hand.bb) }
                count += 1
                tables.insert(hand.table)
                stakes.insert(Stake(bigBlindCents: hand.bb))
            }
            return SessionSummary(key: group.handIDs.first ?? "", start: group.start, end: group.end,
                                  handCount: count, netCents: net, netBB: netBB, tables: tables.sorted(), stakes: stakes.sorted())
        }
        sessionCache = sessions
        return sessions
    }

    // MARK: Perfil

    /// Perfil das últimas `PlayerProfile.recentWindow` mãos e do histórico, mais a evolução mensal.
    /// Lê os facts de todas as mãos uma vez e guarda em cache até a próxima importação ou mudança remota.
    func profile() throws -> ProfileData {
        if let profileCache { return profileCache }
        var descriptor = FetchDescriptor<HandRecord>(sortBy: [SortDescriptor(\.playedAt, order: .reverse)])
        descriptor.propertiesToFetch = [\.facts, \.playedAt, \.bigBlindCents]
        var recentByStake: [Stake: StatCounts] = [:], lifetimeByStake: [Stake: StatCounts] = [:]
        var recentEV: [Double] = [], lifetimeEV: [Double] = []
        var byMonth: [DateComponents: StatCounts] = [:]
        let calendar = Calendar.current
        for (index, record) in try modelContext.fetch(descriptor).enumerated() {
            let facts = FactsCodec.decode(record.facts)
            let ev = facts.sum("ev_net_bb")
            let stake = Stake(bigBlindCents: record.bigBlindCents)
            lifetimeByStake[stake, default: StatCounts()].merge(facts)
            lifetimeEV.append(ev)
            if index < PlayerProfile.recentWindow {
                recentByStake[stake, default: StatCounts()].merge(facts)
                recentEV.append(ev)
            }
            byMonth[calendar.dateComponents([.year, .month], from: record.playedAt), default: StatCounts()].merge(facts)
        }
        let recent = recentByStake.values.merged()
        let recentReference = BenchmarkSet(countsByStake: recentByStake)
        let profile = PlayerProfile(
            recent: recent, lifetime: lifetimeByStake.values.merged(),
            recentStdDevPer100: PlayerProfile.stdDevPer100(perHandBB: recentEV),
            lifetimeStdDevPer100: PlayerProfile.stdDevPer100(perHandBB: lifetimeEV),
            recentReference: recentReference, lifetimeReference: BenchmarkSet(countsByStake: lifetimeByStake)
        )
        let months = byMonth.compactMap { key, counts -> ProfileData.Month? in
            guard let year = key.year, let month = key.month else { return nil }
            return ProfileData.Month(
                period: .month(year: year, month: month), hands: counts["hands"],
                type: PlayerClassifier.type(for: counts).type,
                evBBPer100: counts["hands"] > 0 ? counts.sum("ev_net_bb") / Double(counts["hands"]) * 100 : nil
            )
        }
        .sorted { $0.period.id < $1.period.id }
        let data = ProfileData(profile: profile, recentCounts: recent, recentReference: recentReference, months: months)
        profileCache = data
        return data
    }

    // MARK: Sync

    /// Dá `recordUUID` às linhas migradas do V1 (default ""). Precisa rodar antes de qualquer deduplicação.
    @discardableResult
    func backfillRecordUUIDs() throws -> Int {
        var updated = 0
        while true {
            var descriptor = FetchDescriptor<HandRecord>(predicate: #Predicate { $0.recordUUID == "" })
            descriptor.fetchLimit = Self.batchSize
            let batch = try modelContext.fetch(descriptor)
            if batch.isEmpty { break }
            for record in batch { record.recordUUID = UUID().uuidString }
            updated += batch.count
            try modelContext.save()
        }
        for batch in try modelContext.fetch(FetchDescriptor<ImportBatch>(predicate: #Predicate { $0.recordUUID == "" })) {
            batch.recordUUID = UUID().uuidString
        }
        if modelContext.hasChanges { try modelContext.save() }
        return updated
    }

    /// Remove cópias da mesma mão (e do mesmo arquivo) vindas de aparelhos que importaram antes de sincronizar.
    /// Fica a cópia com menor `recordUUID`: a regra dá o mesmo resultado em todos os aparelhos, então nenhum
    /// apaga a cópia que o outro manteve. Retorna quantas mãos foram removidas.
    @discardableResult
    func deduplicate() throws -> Int {
        var descriptor = FetchDescriptor<HandRecord>(sortBy: [SortDescriptor(\.handID), SortDescriptor(\.recordUUID)])
        descriptor.propertiesToFetch = [\.handID, \.recordUUID]
        var removed = 0
        var previous: String?
        for record in try modelContext.fetch(descriptor) {
            if record.handID == previous {
                modelContext.delete(record)
                removed += 1
            }
            previous = record.handID
        }
        var previousHash: String?
        let batches = FetchDescriptor<ImportBatch>(sortBy: [SortDescriptor(\.fileSHA256), SortDescriptor(\.recordUUID)])
        for batch in try modelContext.fetch(batches) {
            if batch.fileSHA256 == previousHash { modelContext.delete(batch) }
            previousHash = batch.fileSHA256
        }
        // O mesmo relatório pode chegar duas vezes (migração repetida ou dois aparelhos): fica uma cópia.
        var previousReport: String?
        let reports = FetchDescriptor<CoachReportRecord>(sortBy: [SortDescriptor(\.recordUUID), SortDescriptor(\.createdAt)])
        for report in try modelContext.fetch(reports) {
            if report.recordUUID == previousReport { modelContext.delete(report) }
            previousReport = report.recordUUID
        }
        // Perfil dos oponentes marcado em dois aparelhos: vale o mais recente.
        var previousProfile: String?
        let profiles = FetchDescriptor<VillainProfileRecord>(
            sortBy: [SortDescriptor(\.handID), SortDescriptor(\.updatedAt, order: .reverse), SortDescriptor(\.recordUUID)])
        for profile in try modelContext.fetch(profiles) {
            if profile.handID == previousProfile { modelContext.delete(profile) }
            previousProfile = profile.handID
        }
        // Salvar sem mudanças à toa geraria outra notificação de mudança no store.
        if modelContext.hasChanges { try modelContext.save() }
        invalidateCaches()
        return removed
    }

    // MARK: Relatórios do coach

    /// Mais recente primeiro. Linhas que não decodificam (formato futuro) ficam de fora sem apagar nada.
    func coachReports() throws -> [CoachReport] {
        let descriptor = FetchDescriptor<CoachReportRecord>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        let decoder = CoachReport.decoder()
        var seen: Set<String> = []
        return try modelContext.fetch(descriptor).compactMap { record in
            guard seen.insert(record.recordUUID).inserted else { return nil }
            return try? decoder.decode(CoachReport.self, from: record.payload)
        }
    }

    func saveCoachReport(_ report: CoachReport) throws {
        let id = report.id.uuidString
        let existing = try modelContext.fetch(FetchDescriptor<CoachReportRecord>(predicate: #Predicate { $0.recordUUID == id }))
        guard existing.isEmpty else { return }
        modelContext.insert(CoachReportRecord(report: report, payload: try CoachReport.encoder().encode(report)))
        try modelContext.save()
    }

    func deleteCoachReport(id: UUID) throws {
        let key = id.uuidString
        for record in try modelContext.fetch(FetchDescriptor<CoachReportRecord>(predicate: #Predicate { $0.recordUUID == key })) {
            modelContext.delete(record)
        }
        if modelContext.hasChanges { try modelContext.save() }
    }

    /// Traz os JSON do formato antigo para o store e guarda a pasta como `Coach-backup`. Retorna quantos entraram.
    /// Seguro para rodar de novo: relatórios já presentes (mesmo id) são ignorados.
    @discardableResult
    func migrateLegacyReports(from store: CoachReportStore = CoachReportStore()) throws -> Int {
        let legacy = store.loadAll()
        var inserted = 0
        if !legacy.isEmpty {
            let known = Set(try modelContext.fetch(FetchDescriptor<CoachReportRecord>()).map(\.recordUUID))
            let encoder = CoachReport.encoder()
            for report in legacy where !known.contains(report.id.uuidString) {
                modelContext.insert(CoachReportRecord(report: report, payload: try encoder.encode(report)))
                inserted += 1
            }
            if modelContext.hasChanges { try modelContext.save() }
        }
        try store.moveToBackup()
        return inserted
    }

    // MARK: Perfil dos oponentes

    /// Perfil marcado na mão, por jogador. Vazio = todos no padrão.
    func villainStyles(handID: String) throws -> [String: VillainStyle] {
        var descriptor = FetchDescriptor<VillainProfileRecord>(
            predicate: #Predicate { $0.handID == handID },
            sortBy: [SortDescriptor(\.updatedAt, order: .reverse), SortDescriptor(\.recordUUID)])
        descriptor.fetchLimit = 1
        guard let record = try modelContext.fetch(descriptor).first else { return [:] }
        return (try? JSONDecoder().decode([String: VillainStyle].self, from: record.styles)) ?? [:]
    }

    /// Guarda só quem não é `standard`; sem ninguém, apaga o registro.
    func saveVillainStyles(_ styles: [String: VillainStyle], handID: String, now: Date = .now) throws {
        let marked = styles.filter { $0.value != .standard }
        let existing = try modelContext.fetch(FetchDescriptor<VillainProfileRecord>(predicate: #Predicate { $0.handID == handID }))
        if marked.isEmpty {
            existing.forEach(modelContext.delete)
        } else {
            let data = try JSONEncoder().encode(marked)
            if let record = existing.first {
                record.styles = data
                record.updatedAt = now
                existing.dropFirst().forEach(modelContext.delete)
            } else {
                modelContext.insert(VillainProfileRecord(handID: handID, styles: data, updatedAt: now))
            }
        }
        if modelContext.hasChanges { try modelContext.save() }
    }

    /// Outro aparelho pode ter mudado o store: esquece o que estava em memória.
    func invalidateCaches() {
        knownIDs = nil
        sessionCache = nil
        profileCache = nil
    }

    // MARK: Consultas

    /// Soma os `facts` das mãos no período. Agregar em memória é rápido (40 mil mãos em milissegundos).
    func statCounts(from start: Date = .distantPast, to end: Date = .distantFuture) throws -> StatCounts {
        let predicate = #Predicate<HandRecord> { $0.playedAt >= start && $0.playedAt <= end }
        var descriptor = FetchDescriptor<HandRecord>(predicate: predicate)
        descriptor.propertiesToFetch = [\.facts]
        return try modelContext.fetch(descriptor).map { FactsCodec.decode($0.facts) }.merged()
    }

    /// Mãos do período, de um limite ou de todos (`nil`).
    private static func predicate(_ range: ClosedRange<Date>, stake: Stake?) -> Predicate<HandRecord> {
        let start = range.lowerBound, end = range.upperBound
        guard let cents = stake?.bigBlindCents else {
            return #Predicate { $0.playedAt >= start && $0.playedAt <= end }
        }
        return #Predicate { $0.playedAt >= start && $0.playedAt <= end && $0.bigBlindCents == cents }
    }

    /// Contadores do período por limite e curva real vs EV, numa única leitura.
    func dashboard(in range: ClosedRange<Date>, stake: Stake? = nil) throws -> DashboardData {
        var descriptor = FetchDescriptor<HandRecord>(
            predicate: Self.predicate(range, stake: stake),
            sortBy: [SortDescriptor(\.playedAt), SortDescriptor(\.handID)]
        )
        descriptor.propertiesToFetch = [\.facts, \.playedAt, \.bigBlindCents]
        var countsByStake: [Stake: StatCounts] = [:]
        var perHand: [(net: Double, ev: Double)] = []
        for record in try modelContext.fetch(descriptor) {
            let facts = FactsCodec.decode(record.facts)
            countsByStake[Stake(bigBlindCents: record.bigBlindCents), default: StatCounts()].merge(facts)
            perHand.append((facts.sum("net_bb"), facts.sum("ev_net_bb")))
        }
        return DashboardData(countsByStake: countsByStake, curve: ResultCurve(perHand: perHand))
    }

    /// Mãos do período que passam no filtro, já ordenadas, até `limit`. `total` conta todas.
    func hands(in range: ClosedRange<Date>, stake: Stake? = nil, filter: HandFilter,
               limit: Int = 500) throws -> (rows: [HandRow], total: Int) {
        var descriptor = FetchDescriptor<HandRecord>(
            predicate: Self.predicate(range, stake: stake),
            sortBy: [SortDescriptor(\.playedAt, order: .reverse)]
        )
        descriptor.propertiesToFetch = [\.handID, \.playedAt, \.heroPositionRaw, \.heroCards, \.heroNetCents,
                                        \.bigBlindCents, \.wentToShowdown, \.tableName, \.facts]
        // Facts (JSON) só são decodificados quando o filtro ou a ordem precisam, ou para as linhas exibidas.
        let needsFacts = filter.needsFacts
        var rows: [HandRow] = []
        var records: [String: HandRecord] = [:]
        for record in try modelContext.fetch(descriptor) {
            let row = HandRow(record: record, includeFacts: needsFacts)
            guard filter.matches(row) else { continue }
            rows.append(row)
            if !needsFacts { records[row.id] = record }
        }
        let total = rows.count
        switch filter.sort {
        case .newest: break
        case .biggestWin: rows.sort { $0.netBB > $1.netBB }
        case .biggestLoss: rows.sort { $0.netBB < $1.netBB }
        case .unluckiest: rows.sort { $0.luckBB < $1.luckBB }
        }
        if !needsFacts {
            rows = rows.prefix(limit).map { row in records[row.id].map { HandRow(record: $0, includeFacts: true) } ?? row }
        }
        return (Array(rows.prefix(limit)), total)
    }

    /// Todas as mãos da sessão, em ordem cronológica (sessões não se sobrepõem: o intervalo basta).
    func sessionHands(_ session: SessionSummary) throws -> [HandRow] {
        try hands(in: session.start...session.end, filter: HandFilter(), limit: .max).rows.reversed()
    }

    /// Mão completa para o replayer, reparseada do texto bruto.
    func parsedHand(id: String, parser: GGParser = .local()) throws -> ParsedHand? {
        var descriptor = FetchDescriptor<HandRecord>(predicate: #Predicate { $0.handID == id })
        descriptor.fetchLimit = 1
        guard let record = try modelContext.fetch(descriptor).first else { return nil }
        return parser.parse(record.rawText).hands.first
    }

    /// Mãos-chave do período para o coach, já parseadas (até `limit`).
    func coachKeyHands(in range: ClosedRange<Date>, stake: Stake? = nil, limit: Int = 20,
                       parser: GGParser = .local()) throws -> [ParsedHand] {
        var filter = HandFilter()
        filter.sort = .newest
        let rows = try hands(in: range, stake: stake, filter: filter, limit: .max).rows
        let ids = CoachExport.selectKeyHands(
            rows.map { (id: $0.id, netBB: $0.netBB, luckBB: $0.isAllIn ? $0.luckBB : nil) },
            deviations: rows.compactMap { row in row.preflopDeviationSpot.map { (id: row.id, spot: $0) } },
            limit: limit)
        return try ids.compactMap { try parsedHand(id: $0, parser: parser) }
    }

    func handCount() throws -> Int {
        try modelContext.fetchCount(FetchDescriptor<HandRecord>())
    }

    func handsWithWarningsCount() throws -> Int {
        try modelContext.fetchCount(FetchDescriptor<HandRecord>(predicate: #Predicate { $0.hasWarnings == true }))
    }

    /// Sessões que começam no período, mais recentes primeiro. Com `stake`, as que têm mãos daquele limite:
    /// a sessão mista entra inteira, com o resultado de todos os limites dela.
    func sessions(in range: ClosedRange<Date>, stake: Stake? = nil) throws -> [SessionSummary] {
        try allSessions().filter { session in
            range.contains(session.start) && (stake.map { session.stakes.contains($0) } ?? true)
        }.reversed()
    }

    /// Limites da biblioteca, do menor para o maior.
    func availableStakes() throws -> [Stake] {
        Set(try allSessions().flatMap(\.stakes)).sorted()
    }

    /// Meses com sessões, para o filtro de período.
    func availableMonths() throws -> [ReportPeriod] {
        ReportPeriod.months(in: try allSessions().map(\.start))
    }

    func sessions() throws -> [SessionSummary] {
        try allSessions()
    }

    /// Início e fim da sessão mais recente, para o filtro "Último dia jogado".
    /// Com `stake`, a última sessão que tem mãos daquele limite.
    func lastSessionSpan(stake: Stake? = nil) throws -> ClosedRange<Date>? {
        try allSessions().last { session in stake.map { session.stakes.contains($0) } ?? true }.map { $0.start...$0.end }
    }

    // MARK: Reprocessamento

    /// Reinterpreta o horário de todas as mãos no fuso dado (o arquivo do GGPoker não traz fuso;
    /// o horário escrito é o relógio do computador onde o cliente rodou). Refaz as sessões se algo mudou.
    /// Retorna quantas mãos mudaram.
    func applyTimeZone(_ timeZone: TimeZone) throws -> Int {
        var changed = 0
        for hand in try modelContext.fetch(FetchDescriptor<HandRecord>()) {
            guard let date = GGParser.date(fromTimestamp: hand.rawTimestamp, timeZone: timeZone), date != hand.playedAt else { continue }
            hand.playedAt = date
            changed += 1
        }
        if changed > 0 {
            try modelContext.save()
            try rebuildSessions()
        }
        return changed
    }

    /// Recalcula `facts` das mãos com versão antiga, a partir de `rawText`. Retorna quantas mudaram.
    @discardableResult
    func recalculateFactsIfNeeded(parser: GGParser = .local()) throws -> Int {
        let current = HandFacts.version
        var updated = 0
        // Em lotes: cada lote salvo deixa de casar com o predicado, então a próxima busca pega o seguinte.
        while true {
            var descriptor = FetchDescriptor<HandRecord>(predicate: #Predicate { $0.factsVersion < current })
            descriptor.fetchLimit = Self.batchSize
            let stale = try modelContext.fetch(descriptor)
            if stale.isEmpty { break }
            for record in stale {
                if let hand = parser.parse(record.rawText).hands.first {
                    record.apply(facts: HandFacts.extract(from: hand))
                    record.hasWarnings = !hand.warnings.isEmpty
                } else {
                    record.factsVersion = current // texto ilegível: não tentar de novo a cada abertura
                }
                updated += 1
            }
            try modelContext.save()
        }
        if updated > 0 { profileCache = nil }
        return updated
    }

    /// Quantas mãos têm facts de versão antiga (para avisar a UI antes do recálculo).
    func staleFactsCount() throws -> Int {
        let current = HandFacts.version
        return try modelContext.fetchCount(FetchDescriptor<HandRecord>(predicate: #Predicate { $0.factsVersion < current }))
    }

    /// Só para testes: marca todas as mãos como desatualizadas.
    func invalidateFactsForTesting() throws {
        for record in try modelContext.fetch(FetchDescriptor<HandRecord>()) {
            record.factsVersion = 0
            record.facts = Data()
        }
        try modelContext.save()
    }
}
