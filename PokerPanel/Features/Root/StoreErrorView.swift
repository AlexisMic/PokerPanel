import SwiftUI
#if os(macOS)
import AppKit
#endif

/// Tela no lugar do app quando o banco não abre. Não oferece apagar nada: o arquivo fica intacto.
struct StoreErrorView: View {
    let failure: StoreOpenFailure
    @State private var showsDetails = false

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 44))
                .foregroundStyle(.orange)
            Text("Can't open your PokerPanel data")
                .font(.title2.bold())
            Text(message)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 460)
            Text("Your hands and reports were not changed.")
                .font(.callout.weight(.medium))

            HStack {
                #if os(macOS)
                Button("Show Database in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([StoreOpenFailure.defaultStoreURL])
                }
                #endif
                Button("Copy Error Details") { Pasteboard.copy(failure.detail) }
                #if os(macOS)
                Button("Quit") { NSApplication.shared.terminate(nil) }
                    .keyboardShortcut(.defaultAction)
                #endif
            }

            DisclosureGroup("Details", isExpanded: $showsDetails) {
                Text(failure.detail)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: 460)
        }
        .padding(32)
        .macFrame(minWidth: 520, minHeight: 360)
    }

    private var message: LocalizedStringKey {
        switch failure.kind {
        case .newerVersion:
            "Your database was updated by a newer version of PokerPanel, and this version can't read it. Open the latest version of the app."
        case .other:
            "PokerPanel couldn't open its database. Copy the error details and try again after restarting the app."
        }
    }
}

#Preview {
    StoreErrorView(failure: StoreOpenFailure(kind: .newerVersion, detail: "SwiftDataError(unknownDataStoreSchema)"))
}
