import CoreData
import Foundation
import SwiftData

/// Falha ao abrir o banco local. Substitui o `fatalError`: o app mostra uma tela explicando o problema
/// e nunca apaga nem recria o store por conta própria.
struct StoreOpenFailure: Error, Sendable, Equatable {
    enum Kind: Sendable, Equatable {
        /// O banco foi migrado por uma versão mais nova do app (o SwiftData não faz downgrade).
        case newerVersion
        case other
    }

    let kind: Kind
    let detail: String

    init(kind: Kind, detail: String) {
        self.kind = kind
        self.detail = detail
    }

    /// Classifica pelo metadata do arquivo, não pelo erro: o SwiftData lança `unknownDataStoreSchema` no macOS,
    /// mas `loadIssueModelContainer` (genérico) no iOS para o mesmo caso, e o símbolo `.unknownDataStoreSchema`
    /// só existe a partir do macOS/iOS 27.
    init(_ error: any Error, storeURL: URL = Self.defaultStoreURL,
         currentVersion: Schema.Version = SchemaV4.versionIdentifier) {
        let detail = String(describing: error)
        let kind: Kind
        if let stored = Self.storedVersions(at: storeURL) {
            kind = stored.contains { Self.isNewer($0, than: currentVersion) } ? .newerVersion : .other
        } else {
            kind = detail.contains("unknownDataStoreSchema") ? .newerVersion : .other
        }
        self.init(kind: kind, detail: detail)
    }

    /// Arquivo padrão do store (o mesmo de `ModelConfiguration` sem URL), para mostrar no Finder.
    static var defaultStoreURL: URL {
        URL.applicationSupportDirectory.appending(path: "default.store")
    }

    /// `NSStoreModelVersionIdentifiers` do arquivo (o SwiftData grava o `versionIdentifier` do schema, ex. "3.0.0").
    /// Só lê o metadata; `nil` quando não há arquivo ou não dá para ler.
    static func storedVersions(at url: URL) -> [Schema.Version]? {
        guard FileManager.default.fileExists(atPath: url.path()),
              let metadata = try? NSPersistentStoreCoordinator.metadataForPersistentStore(type: .sqlite, at: url),
              let identifiers = metadata[NSStoreModelVersionIdentifiersKey] as? [Any] else { return nil }
        let versions = identifiers.compactMap { parse(String(describing: $0)) }
        return versions.isEmpty ? nil : versions
    }

    static func parse(_ string: String) -> Schema.Version? {
        let parts = string.split(separator: ".").map { Int($0) }
        guard (1...3).contains(parts.count), parts.allSatisfy({ $0 != nil }) else { return nil }
        let numbers = parts.compactMap { $0 } + Array(repeating: 0, count: 3 - parts.count)
        return Schema.Version(numbers[0], numbers[1], numbers[2])
    }

    static func isNewer(_ lhs: Schema.Version, than rhs: Schema.Version) -> Bool {
        (lhs.major, lhs.minor, lhs.patch) > (rhs.major, rhs.minor, rhs.patch)
    }
}
