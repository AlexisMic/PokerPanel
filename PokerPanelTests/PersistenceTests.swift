import Foundation
import PokerCore
import SwiftData
import Testing
@testable import PokerPanel

private final class BundleToken {}

enum AppFixtures {
    static let sessionFiles = [
        "GG20261201-1801 - NLHBlue106 - 0.05 - 0.1 - 6max",
        "GG20261202-2027 - NLHBlue111 - 0.05 - 0.1 - 6max",
        "GG20261219-1140 - NLHBlue30 - 0.05 - 0.1 - 6max",
    ]

    static func url(_ name: String) throws -> URL {
        try #require(Bundle(for: BundleToken.self).url(forResource: name, withExtension: "txt"), "fixture \(name)")
    }

    static func text(_ name: String) throws -> String {
        try String(contentsOf: url(name), encoding: .utf8)
    }

    static let parser = GGParser(options: .init(timeZone: TimeZone(identifier: "America/Sao_Paulo")!))

    /// Importador num container em memória, criado fora do main actor.
    static func makeImporter() async throws -> HandImporter {
        let container = try PokerPanelStore.makeContainer(inMemory: true)
        return await Task.detached { HandImporter(modelContainer: container) }.value
    }
}

@Suite("Persistência e importação")
struct PersistenceTests {
    @Test func importsSessionFilesAndBuildsSessions() async throws {
        let importer = try await AppFixtures.makeImporter()
        let urls = try AppFixtures.sessionFiles.map(AppFixtures.url)
        let report = try await importer.importFiles(at: urls, parser: AppFixtures.parser)

        #expect(report.files == 3)
        #expect(report.inserted == 258)
        #expect(report.duplicates == 0)
        #expect(report.withWarnings == 0)
        #expect(!report.ranOnMainThread)
        #expect(try await importer.handCount() == 258)

        let sessions = try await importer.sessions()
        #expect(sessions.count == 3)
        #expect(sessions.map(\.handCount).reduce(0, +) == 258)
        #expect(sessions[1].tables == ["NLHBlue111"])

        let expectedNet = try AppFixtures.sessionFiles
            .flatMap { AppFixtures.parser.parse(try AppFixtures.text($0)).hands }
            .map { Int($0.heroNet.value) }.reduce(0, +)
        #expect(sessions.map(\.netCents).reduce(0, +) == expectedNet)
    }

    @Test func reimportingTheSameFileIsSkippedByHash() async throws {
        let importer = try await AppFixtures.makeImporter()
        let url = try AppFixtures.url(AppFixtures.sessionFiles[1])
        _ = try await importer.importFiles(at: [url], parser: AppFixtures.parser)
        let second = try await importer.importFiles(at: [url], parser: AppFixtures.parser)
        #expect(second.skippedFiles == [url.lastPathComponent])
        #expect(second.inserted == 0)
        #expect(try await importer.handCount() == 18)
    }

    @Test func sameHandsInAnotherFileAreDuplicates() async throws {
        let importer = try await AppFixtures.makeImporter()
        let text = try AppFixtures.text(AppFixtures.sessionFiles[1])
        let first = try await importer.importText(text, parser: AppFixtures.parser)
        let second = try await importer.importText(text, parser: AppFixtures.parser)
        #expect(first.inserted == 18)
        #expect(second.inserted == 0)
        #expect(second.duplicates == 18)
    }

    @Test func duplicatesInsideOneFileAreCounted() async throws {
        let importer = try await AppFixtures.makeImporter()
        let text = try AppFixtures.text(AppFixtures.sessionFiles[1])
        let report = try await importer.importText(text + "\n\n" + text, parser: AppFixtures.parser)
        #expect(report.inserted == 18)
        #expect(report.duplicates == 18)
    }

    /// O banco devolve exatamente o que o motor puro calcula.
    @Test func storedFactsMatchThePureStatsEngine() async throws {
        let importer = try await AppFixtures.makeImporter()
        var expected = StatCounts()
        for name in AppFixtures.sessionFiles {
            let text = try AppFixtures.text(name)
            _ = try await importer.importText(text, parser: AppFixtures.parser)
            for hand in AppFixtures.parser.parse(text).hands { expected.merge(HandFacts.extract(from: hand)) }
        }
        let stored = try await importer.statCounts()
        #expect(stored.counts == expected.counts)
        #expect(abs(stored.sum("net_bb") - expected.sum("net_bb")) < 0.0001)
        #expect(stored["hands"] == 258)
    }

    @Test func statCountsFilterByDate() async throws {
        let importer = try await AppFixtures.makeImporter()
        for name in AppFixtures.sessionFiles { _ = try await importer.importText(try AppFixtures.text(name), parser: AppFixtures.parser) }
        let sessions = try await importer.sessions()
        let onlySecond = try await importer.statCounts(from: sessions[1].start, to: sessions[1].end)
        #expect(onlySecond["hands"] == 18)
    }

    @Test func recalculatesStaleFactsFromRawText() async throws {
        let importer = try await AppFixtures.makeImporter()
        _ = try await importer.importText(try AppFixtures.text(AppFixtures.sessionFiles[0]), parser: AppFixtures.parser)
        let before = try await importer.statCounts()
        try await importer.invalidateFactsForTesting()
        #expect(try await importer.statCounts()["hands"] == 0)
        let updated = try await importer.recalculateFactsIfNeeded(parser: AppFixtures.parser)
        #expect(updated == 131)
        #expect(try await importer.statCounts().counts == before.counts)
    }

    @Test func handsWithUnknownLinesAreImportedAndFlagged() async throws {
        let importer = try await AppFixtures.makeImporter()
        let text = try AppFixtures.text(AppFixtures.sessionFiles[1])
            .replacingOccurrences(of: "*** SUMMARY ***", with: "Hero: does something new\n*** SUMMARY ***")
        let report = try await importer.importText(text, parser: AppFixtures.parser)
        #expect(report.inserted == 18)
        #expect(report.withWarnings == 18)
        #expect(!report.warningSamples.isEmpty)
        #expect(try await importer.handsWithWarningsCount() == 18)
    }

    @Test func importsNestedFolderAndReportsProgress() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "pokerpanel-\(UUID().uuidString)")
        let nested = root.appending(path: "2026/12")
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        for name in AppFixtures.sessionFiles {
            try FileManager.default.copyItem(at: try AppFixtures.url(name), to: nested.appending(path: "\(name).txt"))
        }
        try Data("não é histórico".utf8).write(to: root.appending(path: "notas.md"))

        let calls = ProgressRecorder()
        let importer = try await AppFixtures.makeImporter()
        let report = try await importer.importFiles(at: [root], parser: AppFixtures.parser) { done, total in
            calls.record(done, total)
        }
        #expect(report.files == 3)
        #expect(report.inserted == 258)
        #expect(calls.values == [[1, 3], [2, 3], [3, 3]])
    }

    @Test func sessionsAndMonthsForDashboard() async throws {
        let importer = try await AppFixtures.makeImporter()
        for name in AppFixtures.sessionFiles { _ = try await importer.importText(try AppFixtures.text(name), parser: AppFixtures.parser) }
        let all = try await importer.sessions(in: ReportPeriod.all.range())
        #expect(all.count == 3)
        #expect(all.map(\.start) == all.map(\.start).sorted(by: >))
        let december = try await importer.sessions(in: ReportPeriod.month(year: 2026, month: 12).range())
        #expect(december.count == 3)
        #expect(try await importer.sessions(in: ReportPeriod.month(year: 2026, month: 11).range()).isEmpty)
        #expect(try await importer.availableMonths().map(\.id) == ["2026-12"])

        let snapshot = DashboardSnapshot(counts: try await importer.statCounts())
        #expect(snapshot.hands == 258)
        #expect(snapshot.positions.map(\.hands).reduce(0, +) == 258)
    }

    @Test func reinterpretsTimestampsInNewTimeZone() async throws {
        let importer = try await AppFixtures.makeImporter()
        _ = try await importer.importText(try AppFixtures.text(AppFixtures.sessionFiles[2]), parser: AppFixtures.parser)
        let before = try await importer.sessions()
        let lisbon = try #require(TimeZone(identifier: "Europe/Lisbon"))

        let changed = try await importer.applyTimeZone(lisbon)
        #expect(changed == 109)
        let after = try await importer.sessions()
        #expect(after.count == before.count)
        // Mesmo relógio de parede, 3 h antes em instante absoluto (Lisboa = UTC+0, São Paulo = UTC−3 em dezembro).
        #expect(before[0].start.timeIntervalSince(after[0].start) == 3 * 3600)
        #expect(try await importer.applyTimeZone(lisbon) == 0)
    }

    @Test func handListFiltersAndReplay() async throws {
        let importer = try await AppFixtures.makeImporter()
        for name in AppFixtures.sessionFiles { _ = try await importer.importText(try AppFixtures.text(name), parser: AppFixtures.parser) }
        let all = ReportPeriod.all.range()

        let everything = try await importer.hands(in: all, filter: HandFilter(), limit: 50)
        #expect(everything.total == 258)
        #expect(everything.rows.count == 50)
        #expect(everything.rows.map(\.playedAt) == everything.rows.map(\.playedAt).sorted(by: >))

        var btnWon = HandFilter()
        btnWon.position = .btn
        btnWon.outcome = .won
        btnWon.sort = .biggestWin
        let btn = try await importer.hands(in: all, filter: btnWon)
        #expect(btn.total > 0)
        #expect(btn.rows.allSatisfy { $0.position == .btn && $0.netCents > 0 })
        #expect(btn.rows.map(\.netBB) == btn.rows.map(\.netBB).sorted(by: >))

        var allIn = HandFilter()
        allIn.allInOnly = true
        let allIns = try await importer.hands(in: all, filter: allIn)
        let dashboard = try await importer.dashboard(in: all)
        #expect(allIns.total == dashboard.counts["allin_hands"])
        #expect(dashboard.curve.points.last?.hand == 258)

        let first = try #require(everything.rows.first)
        let hand = try #require(try await importer.parsedHand(id: first.id, parser: AppFixtures.parser))
        #expect(hand.handID == first.id)
        #expect(HandReplay(hand: hand).steps.count >= 2)
    }

    @Test func handFilterIsPure() {
        let row = HandRow(id: "HD1", playedAt: .now, position: .co, heroCards: [], netCents: -300, bigBlindCents: 10,
                          wentToShowdown: true, tableName: "T", isAllIn: true, luckBB: -12)
        var filter = HandFilter()
        #expect(filter.matches(row))
        filter.outcome = .won
        #expect(!filter.matches(row))
        filter = HandFilter(position: .co, outcome: .lost, showdownOnly: true, allInOnly: true, bigPotsOnly: true)
        #expect(filter.matches(row))
        filter.position = .btn
        #expect(!filter.matches(row))
    }

    @Test func coachKeyHandsAndExport() async throws {
        let importer = try await AppFixtures.makeImporter()
        for name in AppFixtures.sessionFiles { _ = try await importer.importText(try AppFixtures.text(name), parser: AppFixtures.parser) }
        let range = ReportPeriod.all.range()
        let keyHands = try await importer.coachKeyHands(in: range, limit: 10, parser: AppFixtures.parser)
        #expect(keyHands.count == 10)
        let dashboard = try await importer.dashboard(in: range)
        let export = CoachExport(snapshot: DashboardSnapshot(counts: dashboard.counts), sessions: 3, period: "Tudo",
                                 start: .distantPast, end: .now, keyHands: keyHands)
        #expect(export.results.hands == 258)
        #expect(export.keyHands.map(\.id) == keyHands.map(\.handID))
    }

    @Test func coachReportStoreRoundTrip() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "coach-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = CoachReportStore(directory: directory)
        let advice = try JSONDecoder().decode(CoachAdvice.self, from: Data("""
        {"summary":"s","sampleWarning":"w","resultVsLuck":"r","leaks":[],"strengths":[],"handNotes":[],"nextSessionPlan":["p"]}
        """.utf8))
        let export = CoachExport(snapshot: .empty, sessions: 0, period: "Hoje", start: .now, end: .now, keyHands: [])
        let report = CoachReport(id: UUID(), createdAt: Date(timeIntervalSince1970: 1_800_000_000), periodLabel: "Hoje",
                                 export: export, advice: advice, costUSD: 0.05)
        try store.save(report)
        #expect(store.loadAll() == [report])
        store.delete(report)
        #expect(store.loadAll().isEmpty)
    }
}

/// Coleta chamadas de progresso vindas do executor do importer.
final class ProgressRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [[Int]] = []

    func record(_ done: Int, _ total: Int) {
        lock.withLock { storage.append([done, total]) }
    }

    var values: [[Int]] { lock.withLock { storage } }
}
