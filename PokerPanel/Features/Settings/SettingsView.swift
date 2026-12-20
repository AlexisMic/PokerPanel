import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var key = ""
    @State private var isPickingFolder = false

    var body: some View {
        @Bindable var model = model
        Form {
            #if os(macOS)
            Section("Importação automática") {
                if let folder = model.autoImportFolder {
                    LabeledContent("Pasta") {
                        Text(folder.path(percentEncoded: false))
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help(folder.path(percentEncoded: false))
                    }
                    if let status = model.autoImportStatus {
                        Label(status, systemImage: "eye").font(.callout).foregroundStyle(.secondary)
                    }
                    HStack {
                        Button("Trocar pasta…") { isPickingFolder = true }
                        Button("Desligar", role: .destructive) { model.stopAutoImport() }
                    }
                } else {
                    if let status = model.autoImportStatus {
                        Label(status, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    }
                    Button("Escolher pasta do PokerCraft…") { isPickingFolder = true }
                }
                Text("Com o app aberto, cada arquivo novo ou alterado na pasta (e subpastas) é importado sozinho. Mãos repetidas são ignoradas pelo hand ID.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .fileImporter(isPresented: $isPickingFolder, allowedContentTypes: [.folder]) { result in
                if case let .success(url) = result { model.setAutoImportFolder(url) }
            }
            #endif

            Section("iCloud") {
                Toggle("Sincronizar mãos entre Mac, iPhone e iPad", isOn: $model.syncRequested)
                Label(model.syncStatus.text, systemImage: model.syncStatus.systemImage)
                    .foregroundStyle(model.syncStatus.isError ? .orange : .secondary)
                    .font(.callout)
                Text("A mudança vale na próxima abertura do app. Vão para o iCloud as mãos e os arquivos importados; sessões e estatísticas são recalculadas em cada aparelho. Mãos importadas em dois aparelhos antes de sincronizar são deduplicadas pelo ID.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Coach (API da Anthropic)") {
                if model.hasAPIKey {
                    LabeledContent("Chave") {
                        HStack {
                            Label("Salva no Keychain", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
                            Button("Remover", role: .destructive) { model.removeAPIKey() }
                        }
                    }
                }
                SecureField(model.hasAPIKey ? "Substituir chave" : "Chave da API (sk-ant-…)", text: $key)
                    .textContentType(.password)
                HStack {
                    Spacer()
                    Button("Salvar") {
                        model.saveAPIKey(key)
                        key = ""
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(key.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                Text("Crie a chave em console.anthropic.com → API Keys. Ela fica só no Keychain deste aparelho (não vai para o iCloud). Cada análise usa o Claude Opus 5.5 e custa em torno de US$ 0,05 a 0,10.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        #if os(macOS)
        .frame(width: 480)
        .padding()
        #else
        .navigationTitle("Ajustes")
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}
