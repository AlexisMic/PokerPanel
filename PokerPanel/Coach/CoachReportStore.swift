import Foundation
import PokerCore

/// Um relatório do coach salvo: o que foi enviado e o que voltou.
struct CoachReport: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    let createdAt: Date
    let periodLabel: String
    let export: CoachExport
    let advice: CoachAdvice
    let costUSD: Double
}

/// Relatórios em JSON em Application Support (dentro do container do sandbox). Fora do SwiftData
/// de propósito: não exige migração de schema e é fácil de inspecionar.
struct CoachReportStore: Sendable {
    let directory: URL

    init(directory: URL? = nil) {
        self.directory = directory ?? URL.applicationSupportDirectory.appending(path: "PokerPanel/Coach", directoryHint: .isDirectory)
    }

    func save(_ report: CoachReport) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(report).write(to: directory.appending(path: "\(report.id.uuidString).json"), options: .atomic)
    }

    func loadAll() -> [CoachReport] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }
            .compactMap { try? decoder.decode(CoachReport.self, from: Data(contentsOf: $0)) }
            .sorted { $0.createdAt > $1.createdAt }
    }

    func delete(_ report: CoachReport) {
        try? FileManager.default.removeItem(at: directory.appending(path: "\(report.id.uuidString).json"))
    }
}
