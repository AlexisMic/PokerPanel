import Foundation
import SwiftData

/// Falha ao abrir o banco local. Substitui o `fatalError`: o app mostra uma tela explicando o problema
/// e nunca apaga nem recria o store por conta própria.
struct StoreOpenFailure: Error, Sendable, Equatable {
    enum Kind: Sendable, Equatable {
        /// O modelo do arquivo não bate com nenhuma versão do plano de migração. Na prática: o banco foi
        /// migrado por uma versão mais nova do app (o SwiftData não faz downgrade).
        case newerVersion
        case other
    }

    let kind: Kind
    let detail: String

    init(kind: Kind, detail: String) {
        self.kind = kind
        self.detail = detail
    }

    init(_ error: any Error) {
        let detail = String(describing: error)
        let unknownSchema = (error as? SwiftDataError) == .unknownDataStoreSchema || detail.contains("unknownDataStoreSchema")
        self.init(kind: unknownSchema ? .newerVersion : .other, detail: detail)
    }

    /// Arquivo padrão do store (o mesmo de `ModelConfiguration` sem URL), para mostrar no Finder.
    static var defaultStoreURL: URL {
        URL.applicationSupportDirectory.appending(path: "default.store")
    }
}
