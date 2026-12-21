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
    /// Sessão analisada (ID da primeira mão); `nil` em análises de período.
    var sessionKey: String? = nil
    /// `SessionReanalysis.currentCoachVersion` quando foi gerado; ausente nos relatórios antigos.
    var coachVersion: Int? = nil

    /// Versão do coach que fez a análise (os antigos são inferidos pelo schema do export).
    var effectiveCoachVersion: Int {
        SessionReanalysis.coachVersion(stored: coachVersion, exportSchema: export.schema)
    }

    static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

/// Formato antigo (até a V2 do store): um JSON por relatório em Application Support, só neste aparelho.
/// Hoje só é lido uma vez, para migrar para o `CoachReportRecord`, e depois a pasta vira `Coach-backup`.
struct CoachReportStore: Sendable {
    let directory: URL

    init(directory: URL? = nil) {
        self.directory = directory ?? URL.applicationSupportDirectory.appending(path: "PokerPanel/Coach", directoryHint: .isDirectory)
    }

    var backupDirectory: URL { directory.deletingLastPathComponent().appending(path: "Coach-backup", directoryHint: .isDirectory) }

    /// Usado só por testes e para gerar arquivos no formato antigo.
    func save(_ report: CoachReport) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = CoachReport.encoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(report).write(to: directory.appending(path: "\(report.id.uuidString).json"), options: .atomic)
    }

    func loadAll() -> [CoachReport] {
        let decoder = CoachReport.decoder()
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }
            .compactMap { try? decoder.decode(CoachReport.self, from: Data(contentsOf: $0)) }
            .sorted { $0.createdAt > $1.createdAt }
    }

    /// Renomeia a pasta para `Coach-backup` (ou `Coach-backup-2`... se já existir). Nada é apagado.
    func moveToBackup() throws {
        let fm = FileManager.default
        guard fm.fileExists(atPath: directory.path(percentEncoded: false)) else { return }
        var target = backupDirectory
        var suffix = 2
        while fm.fileExists(atPath: target.path(percentEncoded: false)) {
            target = directory.deletingLastPathComponent().appending(path: "Coach-backup-\(suffix)", directoryHint: .isDirectory)
            suffix += 1
        }
        try fm.moveItem(at: directory, to: target)
    }
}
