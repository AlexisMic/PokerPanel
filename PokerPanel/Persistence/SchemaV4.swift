import Foundation
import PokerCore
import SwiftData

/// V4: perfil dos oponentes (`VillainStyle`) que o usuário marca numa mão.
///
/// Entidade separada, ligada pelo `handID`: só acrescenta (migração leve) e o `HandRecord` continua o do V2.
/// Regras do CloudKit seguidas: sem `.unique`, todo atributo com default.
enum SchemaV4: VersionedSchema {
    static let versionIdentifier = Schema.Version(4, 0, 0)

    static var models: [any PersistentModel.Type] {
        [SchemaV2.HandRecord.self, SchemaV2.ImportBatch.self, SchemaV3.CoachReportRecord.self, VillainProfileRecord.self]
    }

    @Model
    final class VillainProfileRecord {
        #Index<VillainProfileRecord>([\.handID])

        var handID: String = ""
        /// `[jogador: VillainStyle]` em JSON, só com quem não é `gto`. Pode ter os nomes da primeira versão
        /// (tight, loose), que o `VillainStyle` converte ao ler.
        var styles: Data = Data()
        /// Entre cópias de dois aparelhos fica a mais recente.
        var updatedAt: Date = Date.distantPast
        /// Desempate da deduplicação, igual em todos os aparelhos.
        var recordUUID: String = ""

        init(handID: String, styles: Data, updatedAt: Date) {
            self.handID = handID
            self.styles = styles
            self.updatedAt = updatedAt
            recordUUID = UUID().uuidString
        }
    }
}
