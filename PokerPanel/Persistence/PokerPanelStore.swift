import Foundation
import PokerCore
import SwiftData

typealias HandRecord = SchemaV2.HandRecord
typealias ImportBatch = SchemaV2.ImportBatch
typealias CoachReportRecord = SchemaV3.CoachReportRecord
typealias VillainProfileRecord = SchemaV4.VillainProfileRecord

enum PokerPanelMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [SchemaV1.self, SchemaV2.self, SchemaV3.self, SchemaV4.self] }

    /// Leve: remove a entidade `SessionRecord` e o relacionamento, e adiciona `recordUUID` com default "".
    /// O preenchimento de `recordUUID` fica no `HandImporter` (estágio custom do SwiftData tem bugs conhecidos
    /// com fetch de tipos do schema novo dentro de `didMigrate`).
    /// V2 → V3 só adiciona `CoachReportRecord` (os JSON antigos entram pelo `HandImporter.migrateLegacyReports`).
    /// V3 → V4 só adiciona `VillainProfileRecord`.
    static var stages: [MigrationStage] {
        [.lightweight(fromVersion: SchemaV1.self, toVersion: SchemaV2.self),
         .lightweight(fromVersion: SchemaV2.self, toVersion: SchemaV3.self),
         .lightweight(fromVersion: SchemaV3.self, toVersion: SchemaV4.self)]
    }
}

enum PokerPanelStore {
    /// Container do iCloud. Precisa existir no time de desenvolvedor e estar na capability iCloud > CloudKit do target.
    static let cloudKitContainerID = "iCloud.com.alexismic.PokerPanel"

    /// - Parameters:
    ///   - url: arquivo do store. `nil` = local padrão (Application Support/default.store, o mesmo do V1).
    ///   - cloudSync: espelha no banco privado do CloudKit. Sem a capability, lança `CloudKitEntitlement.MissingError`
    ///     (o `ModelContainer` em si não lança: o CloudKit derruba o app com `EXC_BREAKPOINT` numa thread de
    ///     background); quem chama deve cair para `cloudSync: false`.
    ///   - entitlement: lido do processo quando `nil`; os testes injetam.
    ///
    /// O default do SwiftData é `.automatic`, que liga o CloudKit sozinho quando o app tem o entitlement.
    /// Por isso o banco é sempre explícito: sync só quando o usuário liga.
    static func makeContainer(
        inMemory: Bool = false, url: URL? = nil, cloudSync: Bool = false,
        entitlement: CloudKitEntitlement.Status? = nil
    ) throws -> ModelContainer {
        if cloudSync, !inMemory, case let .missing(reason) = entitlement ?? CloudKitEntitlement.current() {
            throw CloudKitEntitlement.MissingError(reason: reason)
        }
        let schema = Schema(versionedSchema: SchemaV4.self)
        let database: ModelConfiguration.CloudKitDatabase = (cloudSync && !inMemory) ? .private(cloudKitContainerID) : .none
        let configuration: ModelConfiguration
        if inMemory {
            configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        } else if let url {
            configuration = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: database)
        } else {
            configuration = ModelConfiguration(schema: schema, cloudKitDatabase: database)
        }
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
