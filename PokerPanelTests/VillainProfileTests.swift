import Foundation
import PokerCore
import SwiftData
import Testing
@testable import PokerPanel

/// Perfil dos oponentes salvo na mão (SchemaV4) e a hipótese no `AppModel`.
@Suite("Perfil dos oponentes")
struct VillainProfileTests {
    @Test func savesUpdatesAndClears() async throws {
        let importer = try await AppFixtures.makeImporter()
        #expect(try await importer.villainStyles(handID: "HD1").isEmpty)
        try await importer.saveVillainStyles(["a": .lag, "b": .gto], handID: "HD1")
        try await importer.saveVillainStyles(["c": .nit], handID: "HD2")
        #expect(try await importer.villainStyles(handID: "HD1") == ["a": .lag])
        try await importer.saveVillainStyles(["a": .nit], handID: "HD1")
        #expect(try await importer.villainStyles(handID: "HD1") == ["a": .nit])
        try await importer.saveVillainStyles([:], handID: "HD1")
        #expect(try await importer.villainStyles(handID: "HD1").isEmpty)
        #expect(try await importer.villainStyles(handID: "HD2") == ["c": .nit])
    }

    /// Registro gravado pela primeira versão do "E se?".
    @Test func readsProfilesSavedWithTheOldNames() async throws {
        let container = try PokerPanelStore.makeContainer(inMemory: true)
        let importer = await Task.detached { HandImporter(modelContainer: container) }.value
        let context = ModelContext(container)
        context.insert(VillainProfileRecord(handID: "HD1", styles: Data(#"{"a":"tight","b":"loose"}"#.utf8), updatedAt: .now))
        try context.save()
        #expect(try await importer.villainStyles(handID: "HD1") == ["a": .nit, "b": .lag])
    }

    @Test func newestCopyWinsBetweenDevices() async throws {
        let container = try PokerPanelStore.makeContainer(inMemory: true)
        let importer = await Task.detached { HandImporter(modelContainer: container) }.value
        let context = ModelContext(container)
        for (index, style) in [VillainStyle.lag, .nit, .lag].enumerated() {
            let data = try JSONEncoder().encode(["a": style])
            // O do meio é o mais recente.
            context.insert(VillainProfileRecord(handID: "HD1", styles: data, updatedAt: Date(timeIntervalSince1970: index == 1 ? 100 : Double(index))))
        }
        try context.save()
        #expect(try await importer.villainStyles(handID: "HD1") == ["a": .nit])
        try await importer.deduplicate()
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<VillainProfileRecord>()) == 1)
        #expect(try await importer.villainStyles(handID: "HD1") == ["a": .nit])
    }

    @Test func migratesV3StoreKeepingHandsAndReports() async throws {
        let directory = URL.temporaryDirectory.appending(path: "PokerPanelTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "v3.store")
        let hands = AppFixtures.parser.parse(try AppFixtures.text(AppFixtures.sessionFiles[1])).hands
        let report = try CoachReportsTests.report(0)
        do {
            let schema = Schema(versionedSchema: SchemaV3.self)
            let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)])
            let context = ModelContext(container)
            for hand in hands { context.insert(HandRecord(hand: hand, facts: HandFacts.extract(from: hand))) }
            context.insert(CoachReportRecord(report: report, payload: try CoachReport.encoder().encode(report)))
            try context.save()
        }
        let container = try PokerPanelStore.makeContainer(url: url)
        let importer = await Task.detached { HandImporter(modelContainer: container) }.value
        #expect(try await importer.handCount() == hands.count)
        #expect(try await importer.coachReports() == [report])
        try await importer.saveVillainStyles(["a": .lag], handID: hands[0].handID)
        #expect(try await importer.villainStyles(handID: hands[0].handID) == ["a": .lag])
    }
}
