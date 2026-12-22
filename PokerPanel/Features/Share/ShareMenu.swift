import PokerCore
import SwiftUI
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#endif

/// Botão único de exportação: compartilhar, salvar ou copiar o documento, em imagem (primeira opção) ou PDF.
///
/// No macOS o seletor recebe a URL de um arquivo já gravado. Com dados "prometidos" (o `ShareLink` com
/// `DataRepresentation`) o sistema esconde os serviços que só aceitam arquivos.
struct ShareMenu<Document: ShareableDocument>: View {
    /// `nil` enquanto o documento não está pronto: o botão fica desativado.
    let document: Document?

    #if os(macOS)
    @State private var anchor = ShareAnchor()
    @State private var errorMessage: String?
    #endif

    var body: some View {
        Menu {
            if let document {
                Group { items(document) }.labelStyle(.titleAndIcon)
            }
        } label: {
            Label("Share", systemImage: "square.and.arrow.up")
        }
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(document == nil)
        .help("Share or save as PDF or image")
        #if os(macOS)
        .background(ShareAnchorView(anchor: anchor))
        .alert("Couldn't create the file to share.", isPresented: Binding { errorMessage != nil } set: { if !$0 { errorMessage = nil } }) {
        } message: {
            Text(verbatim: errorMessage ?? "")
        }
        #endif
    }

    #if os(macOS)
    @ViewBuilder
    private func items(_ document: Document) -> some View {
        Button("Share Image…", systemImage: "square.and.arrow.up") { share(document, .png) }
        Button("Share PDF…", systemImage: "document") { share(document, .pdf) }
        Divider()
        Button("Save Image…", systemImage: "square.and.arrow.down") { save(document, .png) }
        Button("Save PDF…", systemImage: "arrow.down.document") { save(document, .pdf) }
        Divider()
        Button("Copy Image", systemImage: "document.on.document") {
            attempt {
                let data = try document.data(.png)
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setData(data, forType: .png)
            }
        }
    }

    private func share(_ document: Document, _ format: ShareFormat) {
        attempt {
            let url = try ShareFile.write(try document.data(format), name: document.fileName(format))
            anchor.present(url)
        }
    }

    private func save(_ document: Document, _ format: ShareFormat) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [format.contentType]
        panel.nameFieldStringValue = document.fileName(format)
        Task {
            let response = if let window = anchor.view?.window {
                await panel.beginSheetModal(for: window)
            } else {
                await panel.begin()
            }
            guard response == .OK, let url = panel.url else { return }
            attempt { try document.data(format).write(to: url, options: .atomic) }
        }
    }

    private func attempt(_ work: () throws -> Void) {
        do { try work() } catch { errorMessage = error.localizedDescription }
    }
    #else
    /// No iOS a folha do sistema já traz salvar em Arquivos/Fotos, copiar e imprimir.
    @ViewBuilder
    private func items(_ document: Document) -> some View {
        ShareLink(item: SharedImage(document: document), preview: SharePreview(Text(verbatim: document.fileName(.png)))) {
            Label("Share Image…", systemImage: "square.and.arrow.up")
        }
        ShareLink(item: SharedPDF(document: document), preview: SharePreview(Text(verbatim: document.fileName(.pdf)))) {
            Label("Share PDF…", systemImage: "document")
        }
    }
    #endif
}

#if os(macOS)
/// View do AppKit atrás do botão, de onde o seletor de compartilhamento abre.
@MainActor
private final class ShareAnchor {
    weak var view: NSView?
    private var picker: NSSharingServicePicker?

    func present(_ url: URL) {
        guard let view else { return }
        let picker = NSSharingServicePicker(items: [url])
        self.picker = picker
        picker.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
    }
}

private struct ShareAnchorView: NSViewRepresentable {
    let anchor: ShareAnchor

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        anchor.view = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) { anchor.view = view }
}
#endif
