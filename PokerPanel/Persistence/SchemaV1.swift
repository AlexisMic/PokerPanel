import Foundation
import PokerCore
import SwiftData

/// Schema versionado desde o dia 1. Ao mudar um modelo, crie `SchemaV2` e um estágio no plano de migração.
enum SchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)

    static var models: [any PersistentModel.Type] {
        [HandRecord.self, SessionRecord.self, ImportBatch.self]
    }

    /// Uma linha por mão. Colunas escalares só para filtrar e ordenar; o resto vive em `facts` e `rawText`.
    /// Sem `@Attribute(.unique)`: a deduplicação é feita no `HandImporter` (CloudKit não aceita constraint única).
    @Model
    final class HandRecord {
        #Index<HandRecord>([\.playedAt], [\.handID])

        var handID: String = ""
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
        /// `StatCounts` da mão em JSON (formato nosso, não Codable composto do SwiftData).
        var facts: Data = Data()
        /// Texto bruto da mão: fonte da verdade para reprocessar.
        var rawText: String = ""
        var session: SessionRecord?

        init(hand: ParsedHand, facts: StatCounts) {
            handID = hand.handID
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

    /// Mãos de qualquer mesa com intervalo de até 30 min entre si.
    @Model
    final class SessionRecord {
        var start: Date = Date.distantPast
        var end: Date = Date.distantPast
        var handCount: Int = 0
        var netCents: Int = 0
        var tables: [String] = []
        @Relationship(deleteRule: .nullify, inverse: \HandRecord.session)
        var hands: [HandRecord] = []

        init(start: Date, end: Date) {
            self.start = start
            self.end = end
        }
    }

    /// Um arquivo importado. O SHA-256 evita reprocessar o mesmo arquivo.
    @Model
    final class ImportBatch {
        var fileName: String = ""
        var fileSHA256: String = ""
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
        }
    }
}

typealias HandRecord = SchemaV1.HandRecord
typealias SessionRecord = SchemaV1.SessionRecord
typealias ImportBatch = SchemaV1.ImportBatch

enum PokerPanelMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [SchemaV1.self] }
    static var stages: [MigrationStage] { [] }
}

enum PokerPanelStore {
    static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        let schema = Schema(versionedSchema: SchemaV1.self)
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory)
        return try ModelContainer(for: schema, migrationPlan: PokerPanelMigrationPlan.self, configurations: [configuration])
    }
}

enum FactsCodec {
    static func encode(_ counts: StatCounts) -> Data {
        (try? JSONEncoder().encode(counts)) ?? Data()
    }

    static func decode(_ data: Data) -> StatCounts {
        (try? JSONDecoder().decode(StatCounts.self, from: data)) ?? .empty
    }
}
