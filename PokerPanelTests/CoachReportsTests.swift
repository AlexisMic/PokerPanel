import Foundation
import PokerCore
import SwiftData
import Testing
@testable import PokerPanel

/// Relatórios do coach no store (SchemaV3): CRUD, migração dos JSON antigos e deduplicação entre aparelhos.
@Suite("Relatórios do coach no store")
struct CoachReportsTests {
    static func report(_ seconds: TimeInterval, sessionKey: String? = nil) throws -> CoachReport {
        let advice = try JSONDecoder().decode(CoachAdvice.self, from: Data("""
        {"summary":"s","sampleWarning":"w","resultVsLuck":"r","leaks":[{"title":"Steal baixo","leakKey":"steal_low",\
        "priority":1,"evidence":"e","fix":"f","handIDs":[]}],"strengths":[],"handNotes":[],"nextSessionPlan":["p"]}
        """.utf8))
        let export = CoachExport(snapshot: .empty, sessions: 0, period: "Hoje", start: .distantPast, end: .distantPast, keyHands: [])
        return CoachReport(id: UUID(), createdAt: Date(timeIntervalSince1970: 1_800_000_000 + seconds), periodLabel: "Hoje",
                           export: export, advice: advice, costUSD: 0.05, sessionKey: sessionKey)
    }

    private static func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "PokerPanelTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func saveLoadAndDelete() async throws {
        let importer = try await AppFixtures.makeImporter()
        let old = try Self.report(0), new = try Self.report(60, sessionKey: "HD123")
        try await importer.saveCoachReport(old)
        try await importer.saveCoachReport(new)
        try await importer.saveCoachReport(new) // de novo: não duplica
        #expect(try await importer.coachReports() == [new, old])
        #expect(try await importer.coachReports().first?.sessionKey == "HD123")
        #expect(try await importer.coachReports().first?.advice.leaks.first?.leakKey == .stat(.steal, .low))

        try await importer.deleteCoachReport(id: old.id)
        #expect(try await importer.coachReports() == [new])
    }

    @Test func legacyJSONMovesIntoTheStoreAndFolderBecomesBackup() async throws {
        let root = try Self.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let legacy = CoachReportStore(directory: root.appending(path: "Coach", directoryHint: .isDirectory))
        let a = try Self.report(0), b = try Self.report(30)
        try legacy.save(a)
        try legacy.save(b)

        let importer = try await AppFixtures.makeImporter()
        try await importer.saveCoachReport(a) // já estava no store: não entra de novo
        #expect(try await importer.migrateLegacyReports(from: legacy) == 1)
        #expect(try await importer.coachReports() == [b, a])
        // Pasta antiga guardada, nada apagado.
        #expect(!FileManager.default.fileExists(atPath: legacy.directory.path(percentEncoded: false)))
        #expect(CoachReportStore(directory: legacy.backupDirectory).loadAll() == [b, a])

        // Rodar de novo (sem pasta) não faz nada.
        #expect(try await importer.migrateLegacyReports(from: legacy) == 0)
        // Uma segunda pasta antiga vira Coach-backup-2.
        try legacy.save(try Self.report(90))
        #expect(try await importer.migrateLegacyReports(from: legacy) == 1)
        #expect(FileManager.default.fileExists(atPath: root.appending(path: "Coach-backup-2").path(percentEncoded: false)))
    }

    @Test func duplicatedReportFromAnotherDeviceIsRemoved() async throws {
        let container = try PokerPanelStore.makeContainer(inMemory: true)
        let importer = await Task.detached { HandImporter(modelContainer: container) }.value
        let report = try Self.report(0)
        // Mesmo relatório gravado duas vezes, como chegaria de dois aparelhos.
        let context = ModelContext(container)
        let payload = try CoachReport.encoder().encode(report)
        context.insert(CoachReportRecord(report: report, payload: payload))
        context.insert(CoachReportRecord(report: report, payload: payload))
        try context.save()

        #expect(try await importer.coachReports() == [report]) // a leitura já ignora a cópia
        try await importer.deduplicate()
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<CoachReportRecord>()) == 1)
    }

    @Test func migratesV2StoreKeepingHands() async throws {
        let directory = try Self.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "v2.store")
        let hands = AppFixtures.parser.parse(try AppFixtures.text(AppFixtures.sessionFiles[0])).hands

        // Store como os builds do M7 até a fase 3 do Perfil gravavam: V2, sem relatórios.
        do {
            let schema = Schema(versionedSchema: SchemaV2.self)
            let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)])
            let context = ModelContext(container)
            for hand in hands { context.insert(SchemaV2.HandRecord(hand: hand, facts: HandFacts.extract(from: hand))) }
            try context.save()
        }

        let container = try PokerPanelStore.makeContainer(url: url)
        let importer = await Task.detached { HandImporter(modelContainer: container) }.value
        #expect(try await importer.handCount() == hands.count)
        #expect(try await importer.coachReports().isEmpty)
        let report = try Self.report(0)
        try await importer.saveCoachReport(report)
        #expect(try await importer.coachReports() == [report])
    }

    @Test func sessionsHaveStableKeysForTheirAnalysis() async throws {
        let importer = try await AppFixtures.makeImporter()
        _ = try await importer.importFiles(at: try AppFixtures.sessionFiles.map(AppFixtures.url), parser: AppFixtures.parser)
        let sessions = try await importer.sessions()
        #expect(!sessions.isEmpty)
        let hands = AppFixtures.sessionFiles.flatMap { (try? AppFixtures.parser.parse(AppFixtures.text($0)).hands) ?? [] }
        for session in sessions {
            // A chave é uma mão do início da sessão.
            #expect(hands.first { $0.handID == session.key }?.playedAt == session.start)
        }
        // Recalcular as sessões não muda as chaves.
        try await importer.rebuildSessions()
        #expect(try await importer.sessions().map(\.key) == sessions.map(\.key))

        let report = try Self.report(0, sessionKey: sessions[0].key)
        try await importer.saveCoachReport(report)
        #expect(try await importer.coachReports().first?.sessionKey == sessions[0].key)
    }
}
