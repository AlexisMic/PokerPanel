import Foundation
import PokerCore
import SwiftData
import Testing
@testable import PokerPanel

/// M7: schema V2 (CloudKit), migração do V1, deduplicação entre aparelhos e importação do iCloud Drive.
@Suite("Sync e schema V2")
struct SyncTests {
    private static func makeStore() async throws -> (ModelContainer, HandImporter) {
        let container = try PokerPanelStore.makeContainer(inMemory: true)
        let importer = await Task.detached { HandImporter(modelContainer: container) }.value
        return (container, importer)
    }

    private static func fixtureHands(_ index: Int) throws -> [ParsedHand] {
        AppFixtures.parser.parse(try AppFixtures.text(AppFixtures.sessionFiles[index])).hands
    }

    private static func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("PokerPanelTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func migratesV1StoreKeepingHandsAndDroppingStoredSessions() async throws {
        let directory = try Self.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("v1.store")
        let hands = try Self.fixtureHands(1)

        // Store como os builds até o M6 gravavam: V1, com SessionRecord ligado às mãos.
        do {
            let schema = Schema(versionedSchema: SchemaV1.self)
            let container = try ModelContainer(
                for: schema, configurations: [ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)]
            )
            let context = ModelContext(container)
            let session = SchemaV1.SessionRecord(start: hands.last!.playedAt, end: hands.first!.playedAt)
            context.insert(session)
            for hand in hands {
                let record = SchemaV1.HandRecord(hand: hand, facts: HandFacts.extract(from: hand))
                context.insert(record)
                record.session = session
            }
            context.insert(SchemaV1.ImportBatch(fileName: "a.txt", fileSHA256: "abc", importedAt: .now))
            try context.save()
        }

        let container = try PokerPanelStore.makeContainer(url: url)
        let importer = await Task.detached { HandImporter(modelContainer: container) }.value
        #expect(try await importer.handCount() == hands.count)
        #expect(try await importer.backfillRecordUUIDs() == hands.count)
        #expect(try await importer.backfillRecordUUIDs() == 0)

        let context = ModelContext(container)
        let uuids = try context.fetch(FetchDescriptor<HandRecord>()).map(\.recordUUID)
        #expect(Set(uuids).count == hands.count)
        #expect(!uuids.contains(""))
        #expect(try context.fetch(FetchDescriptor<ImportBatch>()).allSatisfy { !$0.recordUUID.isEmpty })

        let sessions = try await importer.sessions()
        #expect(sessions.count == 1)
        #expect(sessions[0].handCount == hands.count)
        #expect(try await importer.deduplicate() == 0)
    }

    @Test func deduplicationKeepsTheLowestRecordUUIDOnEveryDevice() async throws {
        let (container, importer) = try await Self.makeStore()
        let hands = try Self.fixtureHands(1)
        let report = try await importer.importText(try AppFixtures.text(AppFixtures.sessionFiles[1]), parser: AppFixtures.parser)
        #expect(report.inserted == hands.count)

        // Simula o CloudKit trazendo as mesmas mãos importadas em outro aparelho, com UUIDs menores e maiores.
        let context = ModelContext(container)
        let local = Dictionary(uniqueKeysWithValues: try context.fetch(FetchDescriptor<HandRecord>()).map { ($0.handID, $0.recordUUID) })
        var remoteUUIDs: [String: String] = [:]
        for (index, hand) in hands.enumerated() {
            let remote = HandRecord(hand: hand, facts: HandFacts.extract(from: hand))
            remote.recordUUID = index.isMultiple(of: 2) ? "00000000-REMOTE" : "ZZZZZZZZ-REMOTE"
            remoteUUIDs[hand.handID] = remote.recordUUID
            context.insert(remote)
        }
        context.insert(ImportBatch(fileName: "x.txt", fileSHA256: "same", importedAt: .now))
        context.insert(ImportBatch(fileName: "x.txt", fileSHA256: "same", importedAt: .now))
        try context.save()
        #expect(try await importer.handCount() == hands.count * 2)

        #expect(try await importer.deduplicate() == hands.count)
        #expect(try await importer.handCount() == hands.count)

        let survivors = try ModelContext(container).fetch(FetchDescriptor<HandRecord>())
        for record in survivors {
            let expected = try min(#require(local[record.handID]), #require(remoteUUIDs[record.handID]))
            #expect(record.recordUUID == expected)
        }
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<ImportBatch>()) == 1)

        // Depois da dedup o cache de IDs foi refeito: reimportar não duplica.
        let again = try await importer.importText(try AppFixtures.text(AppFixtures.sessionFiles[1]), parser: AppFixtures.parser)
        #expect(again.inserted == 0)
        #expect(again.duplicates == hands.count)
    }

    @Test func sessionsFollowHandsArrivingFromAnotherDevice() async throws {
        let (container, importer) = try await Self.makeStore()
        _ = try await importer.importText(try AppFixtures.text(AppFixtures.sessionFiles[0]), parser: AppFixtures.parser)
        #expect(try await importer.sessions().count == 1)

        let context = ModelContext(container)
        for hand in try Self.fixtureHands(2) {
            context.insert(HandRecord(hand: hand, facts: HandFacts.extract(from: hand)))
        }
        try context.save()
        // Cache ainda antigo até a notificação de mudança remota.
        #expect(try await importer.sessions().count == 1)
        await importer.invalidateCaches()
        #expect(try await importer.sessions().count == 2)
        #expect(try await importer.availableMonths().count == 1)
    }

    @Test func iCloudPlaceholdersBecomeRealFileURLs() throws {
        let folder = URL(fileURLWithPath: "/tmp/hh")
        #expect(HandImporter.materializedURL(folder.appendingPathComponent("a.txt"))?.lastPathComponent == "a.txt")
        #expect(HandImporter.materializedURL(folder.appendingPathComponent(".GG2026 - x.txt.icloud"))?.lastPathComponent == "GG2026 - x.txt")
        #expect(HandImporter.materializedURL(folder.appendingPathComponent(".DS_Store")) == nil)
        #expect(HandImporter.materializedURL(folder.appendingPathComponent(".icloud")) == nil)

        let directory = try Self.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let hidden = directory.appendingPathComponent(".git")
        try FileManager.default.createDirectory(at: hidden, withIntermediateDirectories: true)
        for path in ["a.txt", ".b.txt.icloud", ".DS_Store", "notes.md", ".git/c.txt"] {
            try Data("x".utf8).write(to: directory.appendingPathComponent(path))
        }
        let names = HandImporter.expandTextFiles([directory]).map(\.lastPathComponent)
        #expect(names == ["a.txt", "b.txt"])
    }
}
