import Foundation
import SwiftData
import Testing
@testable import PokerPanel

/// Store migrado por uma versão futura do app: abrir com o plano atual tem de falhar com erro classificável
/// (antes era `fatalError`), sem alterar o arquivo.
@Suite("Falha ao abrir o banco")
struct StoreOpenFailureTests {
    /// Simula um schema que só existe numa versão mais nova do app.
    enum FutureSchema: VersionedSchema {
        static let versionIdentifier = Schema.Version(99, 0, 0)
        static var models: [any PersistentModel.Type] {
            [SchemaV2.HandRecord.self, SchemaV2.ImportBatch.self, SchemaV3.CoachReportRecord.self, FutureRecord.self]
        }

        @Model final class FutureRecord {
            var name: String = ""
            init(name: String) { self.name = name }
        }
    }

    @Test func storeFromNewerVersionIsReportedNotCrashed() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PokerPanelTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "future.store")

        do {
            let schema = Schema(versionedSchema: FutureSchema.self)
            let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)])
            let context = ModelContext(container)
            context.insert(FutureSchema.FutureRecord(name: "v99"))
            try context.save()
        }
        let sizeBefore = try FileManager.default.attributesOfItem(atPath: url.path())[.size] as? Int

        var failure: StoreOpenFailure?
        do {
            _ = try PokerPanelStore.makeContainer(url: url)
        } catch {
            failure = StoreOpenFailure(error, storeURL: url)
        }
        #expect(failure?.kind == .newerVersion)
        #expect(FileManager.default.fileExists(atPath: url.path()))
        #expect(try FileManager.default.attributesOfItem(atPath: url.path())[.size] as? Int == sizeBefore)
    }

    @Test func otherErrorsAreGeneric() {
        struct Boom: Error {}
        let missing = FileManager.default.temporaryDirectory.appending(path: "missing-\(UUID().uuidString).store")
        #expect(StoreOpenFailure(Boom(), storeURL: missing).kind == .other)
    }

    @Test func currentStoreWithAnotherErrorIsNotNewer() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PokerPanelTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "current.store")
        do { _ = try PokerPanelStore.makeContainer(url: url) }
        #expect(StoreOpenFailure.storedVersions(at: url) == [SchemaV4.versionIdentifier])
        struct Boom: Error {}
        #expect(StoreOpenFailure(Boom(), storeURL: url).kind == .other)
    }

    @Test func versionParsingAndOrdering() throws {
        let v3 = try #require(StoreOpenFailure.parse("3.0.0"))
        #expect(v3 == SchemaV3.versionIdentifier)
        #expect(StoreOpenFailure.parse("4") == Schema.Version(4, 0, 0))
        #expect(StoreOpenFailure.parse("x.1") == nil)
        #expect(StoreOpenFailure.isNewer(Schema.Version(3, 1, 0), than: v3))
        #expect(!StoreOpenFailure.isNewer(Schema.Version(2, 9, 9), than: v3))
        #expect(!StoreOpenFailure.isNewer(v3, than: v3))
    }
}
