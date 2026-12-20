import Foundation

/// Tamanho e data de modificação de um arquivo: basta para saber se mudou desde a última varredura.
struct FileStamp: Sendable, Hashable {
    let size: Int
    let modified: Date
}

/// Varredura pura da pasta de históricos. Não lê conteúdo, só metadados.
enum FolderScanner {
    /// Todos os .txt da pasta (recursivo, incluindo placeholders do iCloud) com o carimbo atual.
    static func scan(_ folder: URL) -> [URL: FileStamp] {
        var result: [URL: FileStamp] = [:]
        for url in HandImporter.expandTextFiles([folder]) {
            let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            result[url] = FileStamp(size: values?.fileSize ?? 0, modified: values?.contentModificationDate ?? .distantPast)
        }
        return result
    }

    /// Arquivos novos ou alterados desde `previous`, em ordem de caminho. Removidos são ignorados
    /// (as mãos continuam no banco).
    static func changed(previous: [URL: FileStamp], current: [URL: FileStamp]) -> [URL] {
        current.filter { previous[$0.key] != $0.value }.keys.sorted { $0.path < $1.path }
    }
}

/// Bookmark com escopo de segurança: no sandbox, é o que permite reabrir a pasta escolhida em outro início do app.
enum FolderBookmark {
    static let defaultsKey = "autoImportFolderBookmark"

    static func save(_ url: URL, defaults: UserDefaults = .standard) throws {
        #if os(macOS)
        let data = try url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
        #else
        let data = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        #endif
        defaults.set(data, forKey: defaultsKey)
    }

    /// URL da pasta salva, renovando o bookmark se o sistema disser que ficou velho (pasta movida, por exemplo).
    static func resolve(defaults: UserDefaults = .standard) throws -> URL? {
        guard let data = defaults.data(forKey: defaultsKey) else { return nil }
        var isStale = false
        #if os(macOS)
        let url = try URL(resolvingBookmarkData: data, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &isStale)
        #else
        let url = try URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &isStale)
        #endif
        if isStale {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            try save(url, defaults: defaults)
        }
        return url
    }

    static func clear(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: defaultsKey)
    }
}
