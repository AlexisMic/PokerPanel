import Foundation

/// Avisa quando a pasta muda. O `DispatchSource` cobre arquivos criados ou renomeados no nível de cima
/// (onde o PokerCraft grava); a varredura periódica pega subpastas e qualquer evento perdido.
/// Quem recebe o aviso faz debounce e compara carimbos, então avisos a mais não custam nada.
@MainActor
final class FolderWatcher {
    private var source: (any DispatchSourceFileSystemObject)?
    private var timer: Task<Void, Never>?

    init(url: URL, interval: Duration = .seconds(120), onChange: @escaping @MainActor @Sendable () -> Void) {
        let descriptor = open(url.path, O_EVTONLY)
        if descriptor >= 0 {
            let source = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: descriptor, eventMask: [.write, .rename, .delete, .extend, .link], queue: .main
            )
            source.setEventHandler { MainActor.assumeIsolated { onChange() } }
            source.setCancelHandler { close(descriptor) }
            source.resume()
            self.source = source
        }
        timer = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: interval)
                guard !Task.isCancelled else { break }
                onChange()
            }
        }
    }

    /// Precisa ser chamado antes de soltar o watcher (deinit não pode tocar o estado do main actor).
    func stop() {
        source?.cancel()
        source = nil
        timer?.cancel()
        timer = nil
    }
}
