import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var key = ""

    var body: some View {
        Form {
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
                Text("Crie a chave em console.anthropic.com → API Keys. Ela fica só no Keychain deste Mac. Cada análise usa o Claude Opus 5.5 e custa em torno de US$ 0,05 a 0,10.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .padding()
    }
}
