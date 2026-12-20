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

struct SessionSummary: Sendable, Equatable, Identifiable {
    var id: Date { start }
    let start: Date
    let end: Date
    let handCount: Int
    let netCents: Int
    let tables: [String]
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
            guard let data = try? Data(contentsOf: url), let text = String(data: data, encoding: .utf8) else {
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
                    report.warningSamples.append("\(hand.handID): \(warning)")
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
            let enumerator = FileManager.default.enumerator(
                at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles, .skipsPackageDescendants]
            )
            let items = (enumerator?.allObjects as? [URL]) ?? []
            return items.filter { $0.pathExtension.lowercased() == "txt" }.sorted { $0.path < $1.path }
        }
    }

    // MARK: Sessões

    /// Refaz todas as sessões (30 min de intervalo entre mãos de qualquer mesa).
    func rebuildSessions() throws {
        try modelContext.delete(model: SessionRecord.self)
        let hands = try modelContext.fetch(FetchDescriptor<HandRecord>(sortBy: [SortDescriptor(\.playedAt)]))
        let byID = Dictionary(hands.map { ($0.handID, $0) }, uniquingKeysWith: { first, _ in first })
        for group in SessionGrouping.group(hands.map { (id: $0.handID, playedAt: $0.playedAt) }) {
            let session = SessionRecord(start: group.start, end: group.end)
            modelContext.insert(session)
            var tables = Set<String>()
            for id in group.handIDs {
                guard let hand = byID[id] else { continue }
                hand.session = session
                session.handCount += 1
                session.netCents += hand.heroNetCents
                tables.insert(hand.tableName)
            }
            session.tables = tables.sorted()
        }
        try modelContext.save()
    }

    // MARK: Consultas

    /// Soma os `facts` das mãos no período. Agregar em memória é rápido (40 mil mãos em milissegundos).
    func statCounts(from start: Date = .distantPast, to end: Date = .distantFuture) throws -> StatCounts {
        let predicate = #Predicate<HandRecord> { $0.playedAt >= start && $0.playedAt <= end }
        var descriptor = FetchDescriptor<HandRecord>(predicate: predicate)
        descriptor.propertiesToFetch = [\.facts]
        return try modelContext.fetch(descriptor).map { FactsCodec.decode($0.facts) }.merged()
    }

    /// Contadores do período e curva real vs EV, numa única leitura.
    func dashboard(in range: ClosedRange<Date>) throws -> (counts: StatCounts, curve: ResultCurve) {
        let start = range.lowerBound, end = range.upperBound
        var descriptor = FetchDescriptor<HandRecord>(
            predicate: #Predicate { $0.playedAt >= start && $0.playedAt <= end },
            sortBy: [SortDescriptor(\.playedAt), SortDescriptor(\.handID)]
        )
        descriptor.propertiesToFetch = [\.facts, \.playedAt]
        var counts = StatCounts()
        var perHand: [(net: Double, ev: Double)] = []
        for record in try modelContext.fetch(descriptor) {
            let facts = FactsCodec.decode(record.facts)
            counts.merge(facts)
            perHand.append((facts.sum("net_bb"), facts.sum("ev_net_bb")))
        }
        return (counts, ResultCurve(perHand: perHand))
    }

    /// Mãos do período que passam no filtro, já ordenadas, até `limit`. `total` conta todas.
    func hands(in range: ClosedRange<Date>, filter: HandFilter, limit: Int = 500) throws -> (rows: [HandRow], total: Int) {
        let start = range.lowerBound, end = range.upperBound
        var descriptor = FetchDescriptor<HandRecord>(
            predicate: #Predicate { $0.playedAt >= start && $0.playedAt <= end },
            sortBy: [SortDescriptor(\.playedAt, order: .reverse)]
        )
        descriptor.propertiesToFetch = [\.handID, \.playedAt, \.heroPositionRaw, \.heroCards, \.heroNetCents,
                                        \.bigBlindCents, \.wentToShowdown, \.tableName, \.facts]
        // Facts (JSON) só são decodificados quando o filtro ou a ordem precisam, ou para as linhas exibidas.
        let needsFacts = filter.allInOnly || filter.sort == .unluckiest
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

    /// Mão completa para o replayer, reparseada do texto bruto.
    func parsedHand(id: String, parser: GGParser = .local()) throws -> ParsedHand? {
        var descriptor = FetchDescriptor<HandRecord>(predicate: #Predicate { $0.handID == id })
        descriptor.fetchLimit = 1
        guard let record = try modelContext.fetch(descriptor).first else { return nil }
        return parser.parse(record.rawText).hands.first
    }

    /// Mãos-chave do período para o coach, já parseadas (até `limit`).
    func coachKeyHands(in range: ClosedRange<Date>, limit: Int = 15, parser: GGParser = .local()) throws -> [ParsedHand] {
        var filter = HandFilter()
        filter.sort = .newest
        let rows = try hands(in: range, filter: filter, limit: .max).rows
        let ids = CoachExport.selectKeyHands(rows.map { (id: $0.id, netBB: $0.netBB, luckBB: $0.isAllIn ? $0.luckBB : nil) }, limit: limit)
        return try ids.compactMap { try parsedHand(id: $0, parser: parser) }
    }

    func handCount() throws -> Int {
        try modelContext.fetchCount(FetchDescriptor<HandRecord>())
    }

    func handsWithWarningsCount() throws -> Int {
        try modelContext.fetchCount(FetchDescriptor<HandRecord>(predicate: #Predicate { $0.hasWarnings == true }))
    }

    /// Sessões que começam no período, mais recentes primeiro.
    func sessions(in range: ClosedRange<Date>) throws -> [SessionSummary] {
        let start = range.lowerBound, end = range.upperBound
        let descriptor = FetchDescriptor<SessionRecord>(
            predicate: #Predicate { $0.start >= start && $0.start <= end },
            sortBy: [SortDescriptor(\.start, order: .reverse)]
        )
        return try modelContext.fetch(descriptor).map {
            SessionSummary(start: $0.start, end: $0.end, handCount: $0.handCount, netCents: $0.netCents, tables: $0.tables)
        }
    }

    /// Meses com sessões, para o filtro de período.
    func availableMonths() throws -> [ReportPeriod] {
        var descriptor = FetchDescriptor<SessionRecord>()
        descriptor.propertiesToFetch = [\.start]
        return ReportPeriod.months(in: try modelContext.fetch(descriptor).map(\.start))
    }

    func sessions() throws -> [SessionSummary] {
        try modelContext.fetch(FetchDescriptor<SessionRecord>(sortBy: [SortDescriptor(\.start)])).map {
            SessionSummary(start: $0.start, end: $0.end, handCount: $0.handCount, netCents: $0.netCents, tables: $0.tables)
        }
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
