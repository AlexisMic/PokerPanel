import Foundation
import SwiftData

/// V3: relatórios do coach saem dos arquivos JSON e entram no store, para sincronizar pelo iCloud.
///
/// Só adiciona `CoachReportRecord` (migração leve); `HandRecord` e `ImportBatch` continuam os do V2.
/// Regras do CloudKit seguidas: sem `.unique`, todo atributo com default ou opcional.
enum SchemaV3: VersionedSchema {
    static let versionIdentifier = Schema.Version(3, 0, 0)

    static var models: [any PersistentModel.Type] {
        [SchemaV2.HandRecord.self, SchemaV2.ImportBatch.self, CoachReportRecord.self]
    }

    /// Um relatório do coach (`CoachReport` inteiro em JSON: export enviado + resposta), uns 20 a 40 KB.
    /// Cabe com folga no limite de 1 MB por registro do CloudKit.
    @Model
    final class CoachReportRecord {
        #Index<CoachReportRecord>([\.createdAt])

        /// `CoachReport.id`. Igual em todos os aparelhos; cópias repetidas são removidas na deduplicação.
        var recordUUID: String = ""
        var createdAt: Date = Date.distantPast
        /// Sessão analisada (ID da primeira mão); `nil` em análises de período.
        var sessionKey: String?
        /// Versão do formato de `payload` (o `CoachExport.schema` vai dentro dele).
        var payloadVersion: Int = 1
        var payload: Data = Data()

        init(report: CoachReport, payload: Data) {
            recordUUID = report.id.uuidString
            createdAt = report.createdAt
            sessionKey = report.sessionKey
            self.payload = payload
        }
    }
}
