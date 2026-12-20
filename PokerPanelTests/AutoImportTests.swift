import Foundation
import PokerCore
import Testing
@testable import PokerPanel

@Suite("Importação automática")
struct AutoImportTests {
    private static func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("PokerPanelAuto-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func scannerReportsOnlyNewAndChangedTextFiles() throws {
        let folder = try Self.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data("a".utf8).write(to: folder.appendingPathComponent("a.txt"))
        try Data("b".utf8).write(to: folder.appendingPathComponent("b.txt"))
        try Data("x".utf8).write(to: folder.appendingPathComponent("notes.md"))

        let first = FolderScanner.scan(folder)
        #expect(FolderScanner.changed(previous: [:], current: first).map(\.lastPathComponent) == ["a.txt", "b.txt"])
        #expect(FolderScanner.changed(previous: first, current: first).isEmpty)

        // Arquivo novo numa subpasta e um arquivo que cresceu (PokerCraft regravando).
        let sub = folder.appendingPathComponent("2026-12")
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        try Data("c".utf8).write(to: sub.appendingPathComponent("c.txt"))
        try Data("bb".utf8).write(to: folder.appendingPathComponent("b.txt"))
        try FileManager.default.removeItem(at: folder.appendingPathComponent("a.txt"))

        let second = FolderScanner.scan(folder)
        // Ordem por caminho: ".../2026-12/c.txt" vem antes de ".../b.txt".
        #expect(FolderScanner.changed(previous: first, current: second).map(\.lastPathComponent) == ["c.txt", "b.txt"])
    }

    @Test func secondScanImportsOnlyTheNewFile() async throws {
        let folder = try Self.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let names = AppFixtures.sessionFiles
        try FileManager.default.copyItem(at: AppFixtures.url(names[0]), to: folder.appendingPathComponent("\(names[0]).txt"))
        let importer = try await AppFixtures.makeImporter()

        let first = FolderScanner.scan(folder)
        let firstReport = try await importer.importFiles(at: FolderScanner.changed(previous: [:], current: first), parser: AppFixtures.parser)
        #expect(firstReport.files == 1)

        try FileManager.default.copyItem(at: AppFixtures.url(names[1]), to: folder.appendingPathComponent("\(names[1]).txt"))
        let second = FolderScanner.scan(folder)
        let changed = FolderScanner.changed(previous: first, current: second)
        #expect(changed.map(\.lastPathComponent) == ["\(names[1]).txt"])
        let report = try await importer.importFiles(at: changed, parser: AppFixtures.parser)
        #expect(report.inserted == AppFixtures.parser.parse(try AppFixtures.text(names[1])).hands.count)
        #expect(report.duplicates == 0)
    }

    @Test func bookmarkRoundTrip() throws {
        let folder = try Self.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let defaults = try #require(UserDefaults(suiteName: "PokerPanelTests-\(UUID().uuidString)"))
        #expect(try FolderBookmark.resolve(defaults: defaults) == nil)
        try FolderBookmark.save(folder, defaults: defaults)
        let resolved = try #require(try FolderBookmark.resolve(defaults: defaults))
        #expect(resolved.standardizedFileURL.resolvingSymlinksInPath().path == folder.standardizedFileURL.resolvingSymlinksInPath().path)
        FolderBookmark.clear(defaults: defaults)
        #expect(try FolderBookmark.resolve(defaults: defaults) == nil)
    }

    @MainActor
    @Test func watcherFiresWhenAFileAppears() async throws {
        let folder = try Self.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let (events, continuation) = AsyncStream.makeStream(of: Void.self)
        let watcher = FolderWatcher(url: folder, interval: .seconds(3600)) { continuation.yield() }
        defer { watcher.stop() }

        try Data("x".utf8).write(to: folder.appendingPathComponent("new.txt"))
        let fired = await withTaskGroup(of: Bool.self) { group in
            group.addTask { for await _ in events { return true }; return false }
            group.addTask { try? await Task.sleep(for: .seconds(5)); return false }
            let first = await group.next() ?? false
            group.cancelAll()
            continuation.finish()
            return first
        }
        #expect(fired)
    }
}
