import Foundation
import PokerCore
import SwiftData

/// Schema compatível com CloudKit (M7).
///
/// Mudanças em relação ao V1:
/// - `SessionRecord` saiu: sessão é dado derivado das mãos e, sincronizada, duplicaria entre aparelhos.
///   Agora é calculada em memória pelo `HandImporter` (com cache).
/// - `recordUUID` em `HandRecord` e `ImportBatch`: desempate determinístico na deduplicação entre aparelhos
///   (sem ele, dois aparelhos podiam apagar cada um a "outra" cópia e perder a mão).
///
/// Regras do CloudKit seguidas: sem `.unique`, todo atributo com default ou opcional, sem relacionamentos obrigatórios.
enum SchemaV2: VersionedSchema {
    static let versionIdentifier = Schema.Version(2, 0, 0)

    static var models: [any PersistentModel.Type] {
        [HandRecord.self, ImportBatch.self]
    }

    /// Uma linha por mão. Colunas escalares só para filtrar e ordenar; o resto vive em `facts` e `rawText`.
    @Model
    final class HandRecord {
        #Index<HandRecord>([\.playedAt], [\.handID])

        var handID: String = ""
        /// Identidade da linha, igual em todos os aparelhos depois de sincronizar. Vazio só em linhas migradas do V1
        /// até o `HandImporter.backfillRecordUUIDs()` rodar.
        var recordUUID: String = ""
        var playedAt: Date = Date.distantPast
        /// Data e hora como no arquivo, sem fuso.
        var rawTimestamp: String = ""
        var bigBlindCents: Int = 0
        /// "NL10", "NL25"...
        var stakeKey: String = ""
        var tableName: String = ""
        var tableSize: Int = 0
        var heroPositionRaw: String?
        var heroCards: String = ""
        var heroNetCents: Int = 0
        var wentToShowdown: Bool = false
        var hasWarnings: Bool = false
        /// Versão de `HandFacts` usada para gerar `facts`. Menor que a atual = recalcular a partir de `rawText`.
        var factsVersion: Int = 0
        /// `StatCounts` da mão em JSON.
        var facts: Data = Data()
        /// Texto bruto da mão: fonte da verdade para reprocessar.
        var rawText: String = ""

        init(hand: ParsedHand, facts: StatCounts) {
            handID = hand.handID
            recordUUID = UUID().uuidString
            playedAt = hand.playedAt
            rawTimestamp = hand.rawTimestamp
            bigBlindCents = Int(hand.bigBlind.value)
            stakeKey = "NL\(hand.bigBlind.value)"
            tableName = hand.tableName
            tableSize = hand.tableSize
            heroPositionRaw = hand.heroPosition?.rawValue
            heroCards = hand.heroCards.map(\.description).joined(separator: " ")
            heroNetCents = Int(hand.heroNet.value)
            hasWarnings = !hand.warnings.isEmpty
            rawText = hand.rawText
            apply(facts: facts)
        }

        func apply(facts counts: StatCounts) {
            facts = FactsCodec.encode(counts)
            factsVersion = HandFacts.version
            wentToShowdown = counts["wtsd"] > 0
        }

        var heroPosition: Position? { heroPositionRaw.flatMap(Position.init(rawValue:)) }
    }

    /// Um arquivo importado. O SHA-256 evita reprocessar o mesmo arquivo (também vindo de outro aparelho).
    @Model
    final class ImportBatch {
        var fileName: String = ""
        var fileSHA256: String = ""
        var recordUUID: String = ""
        var importedAt: Date = Date.distantPast
        var parsedHands: Int = 0
        var newHands: Int = 0
        var duplicates: Int = 0
        var rejected: Int = 0
        var withWarnings: Int = 0

        init(fileName: String, fileSHA256: String, importedAt: Date) {
            self.fileName = fileName
            self.fileSHA256 = fileSHA256
            self.importedAt = importedAt
            recordUUID = UUID().uuidString
        }
    }
}
