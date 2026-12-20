import PokerCore
import SwiftUI

/// Pede permissão antes do primeiro envio para a Anthropic (App Store 5.1.2(i)): o que vai, o que não vai,
/// para quem, e o link da política de privacidade.
struct CoachConsentView: View {
    /// Rótulo do botão de aceite ("Allow and Analyze" quando há análise esperando).
    let acceptTitle: LocalizedStringKey
    /// Export que seria enviado, para o usuário ver o JSON exato.
    let preview: @MainActor () async throws -> CoachExport
    let onAccept: () -> Void
    let onDecline: () -> Void

    @State private var previewJSON: String?
    @State private var previewError: String?
    @State private var isLoadingPreview = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("To analyze your game, PokerPanel sends a summary of your hands to Anthropic, the company that makes Claude. Nothing is sent until you allow it.")
                        .fixedSize(horizontal: false, vertical: true)

                    group("What is sent", systemImage: "arrow.up.circle", items: CoachConsent.categories.map(\.text))
                    group("What is never sent", systemImage: "nosign", items: CoachConsent.ExcludedData.allCases.map(\.text))

                    VStack(alignment: .leading, spacing: 6) {
                        Label("Who receives it", systemImage: "building.2").font(.headline)
                        Text("Anthropic receives the data only to write the analysis and doesn't use it to train its models. The analysis comes back to this app and is saved with your hands.")
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Text("You can revoke this permission at any time in Settings → Coach.")
                        .font(.callout)
                        .foregroundStyle(.secondary)

                    HStack(spacing: 16) {
                        Link("Privacy Policy", destination: PrivacyPolicy.url)
                        Button(previewJSON == nil ? "Show exactly what will be sent" : "Hide data") { togglePreview() }
                            .buttonStyle(.link)
                            .disabled(isLoadingPreview)
                        if isLoadingPreview { ProgressView().controlSize(.small) }
                    }
                    if let previewError {
                        Text(verbatim: previewError).font(.caption).foregroundStyle(.orange)
                    }
                    if let previewJSON {
                        ScrollView(.horizontal) {
                            Text(verbatim: previewJSON)
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                                .padding(8)
                        }
                        .frame(maxHeight: 220)
                        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle("Send data to the coach?")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Not Now", action: onDecline)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(acceptTitle, action: onAccept)
                }
            }
        }
        #if os(macOS)
        .frame(width: 520, height: 600)
        #endif
    }

    private func group(_ title: LocalizedStringKey, systemImage: String, items: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: systemImage).font(.headline)
            ForEach(items, id: \.self) { item in
                Label { Text(verbatim: item) } icon: { Image(systemName: "circle.fill").font(.system(size: 5)) }
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func togglePreview() {
        if previewJSON != nil {
            previewJSON = nil
            return
        }
        isLoadingPreview = true
        previewError = nil
        Task {
            defer { isLoadingPreview = false }
            do {
                previewJSON = try await preview().prettyJSON()
            } catch {
                previewError = error.localizedDescription
            }
        }
    }
}

/// Endereço da política de privacidade (GitHub Pages), no idioma do app.
enum PrivacyPolicy {
    static let baseURL = URL(string: "https://alexismic.github.io/pokerpanel-site/")!

    static var url: URL {
        switch CoachLanguage.current {
        case .portuguese: baseURL.appending(path: "pt-BR/")
        case .english: baseURL
        }
    }
}

extension CoachConsent.DataCategory {
    var text: String {
        switch self {
        case .aggregateStats:
            String(localized: "Aggregate stats and results for the period or session, overall and by position")
        case .keyHands:
            String(localized: "Up to 15 key hands: your cards, position, actions in big blinds, cards shown and result")
        case .profile:
            String(localized: "Your player type and level, as calculated by the app")
        case .previousLeaks:
            String(localized: "The leaks from your previous analysis")
        }
    }
}

extension CoachConsent.ExcludedData {
    var text: String {
        switch self {
        case .rawHandHistory: String(localized: "Your hand history files")
        case .heroScreenName: String(localized: "Your poker site username")
        case .opponentNames: String(localized: "Opponents' names (they appear only by position)")
        case .perHandMoney: String(localized: "Money amounts of individual hands")
        }
    }
}

extension CoachExport {
    /// JSON indentado, só para leitura humana (o envio usa `jsonString()`).
    func prettyJSON() -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return (try? String(decoding: encoder.encode(self), as: UTF8.self)) ?? "{}"
    }
}
