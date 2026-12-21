import PokerCore
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var key = ""
    @State private var isPickingFolder = false
    @State private var language = AppLanguageStore().selection
    @State private var isReviewingConsent = false
    @State private var isShowingGlossary = false

    var body: some View {
        @Bindable var model = model
        Form {
            #if os(macOS)
            Section("Auto-import") {
                if let folder = model.autoImportFolder {
                    LabeledContent("Folder") {
                        Text(folder.path(percentEncoded: false))
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help(folder.path(percentEncoded: false))
                    }
                    if let status = model.autoImportStatus {
                        Label(status, systemImage: "eye").font(.callout).foregroundStyle(.secondary)
                    }
                    HStack {
                        Button("Change Folder…") { isPickingFolder = true }
                        Button("Turn Off", role: .destructive) { model.stopAutoImport() }
                    }
                } else {
                    if let status = model.autoImportStatus {
                        Label(status, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    }
                    Button("Choose PokerCraft Folder…") { isPickingFolder = true }
                }
                Text("While the app is open, every new or changed file in the folder (and subfolders) is imported automatically. Repeated hands are skipped by hand ID.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .fileImporter(isPresented: $isPickingFolder, allowedContentTypes: [.folder]) { result in
                if case let .success(url) = result { model.setAutoImportFolder(url) }
            }
            #endif

            Section("Language") {
                Picker("App language", selection: $language) {
                    ForEach(AppLanguage.allCases) { Text($0.label).tag($0) }
                }
                .onChange(of: language) { _, newValue in AppLanguageStore().selection = newValue }
                if AppLanguageStore.effective(language) != AppLanguageStore.running {
                    #if os(macOS)
                    HStack {
                        Label("Reopen the app to apply the new language.", systemImage: "arrow.clockwise")
                            .foregroundStyle(.orange)
                        Spacer()
                        Button("Reopen Now") { AppRelauncher.relaunch() }
                    }
                    #else
                    Label("Close and reopen the app to apply the new language.", systemImage: "arrow.clockwise")
                        .foregroundStyle(.orange)
                    #endif
                }
                Text("The coach also answers in this language. \"System\" follows the language set in System Settings.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Stats") {
                Button("Stat Glossary…") { isShowingGlossary = true }
                Text("What each stat measures and the range of a winning NL10 6-max player. Each stat also has an ⓘ button on the dashboard.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("iCloud") {
                Toggle("Sync hands across Mac, iPhone and iPad", isOn: $model.syncRequested)
                Label(model.syncStatus.text, systemImage: model.syncStatus.systemImage)
                    .foregroundStyle(model.syncStatus.isError ? .orange : .secondary)
                    .font(.callout)
                Text("Takes effect the next time the app opens. Hands and imported files go to iCloud; sessions and stats are recalculated on each device. Hands imported on two devices before syncing are deduplicated by ID.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Coach (Anthropic API)") {
                LabeledContent("Data sharing") {
                    if let consent = model.coachConsent, model.hasCoachConsent {
                        HStack {
                            Text("Allowed on \(consent.acceptedAt.formatted(date: .abbreviated, time: .omitted))")
                                .foregroundStyle(.secondary)
                            Button("Revoke", role: .destructive) { model.revokeCoachConsent() }
                        }
                    } else {
                        HStack {
                            Text("Not allowed").foregroundStyle(.secondary)
                            Button("Review…") { isReviewingConsent = true }
                        }
                    }
                }
                Link("Privacy Policy", destination: PrivacyPolicy.url)
                if model.hasAPIKey {
                    LabeledContent("Key") {
                        HStack {
                            Label("Saved in Keychain", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
                            Button("Remove", role: .destructive) { model.removeAPIKey() }
                        }
                    }
                }
                SecureField(model.hasAPIKey ? "Replace key" : "API key (sk-ant-…)", text: $key)
                    .textContentType(.password)
                HStack {
                    Spacer()
                    Button("Save") {
                        model.saveAPIKey(key)
                        key = ""
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(key.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                #if os(macOS)
                Toggle("Analyze new sessions automatically", isOn: $model.autoAnalyzeSessions)
                    .disabled(!model.hasAPIKey || !model.hasCoachConsent)
                Text("Off: the app asks when a session with \(SessionCoachPolicy.minimumHands) or more hands ends. On: it analyzes by itself, up to \(SessionCoachPolicy.dailyAutoLimit) sessions a day, and notifies you.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                #endif
                Text("Create the key at console.anthropic.com → API Keys. It stays only in this device's Keychain (it doesn't go to iCloud). Each analysis uses Claude Opus 5.5 and costs about US$0.05 to $0.10.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $isShowingGlossary) {
            StatGlossaryView { isShowingGlossary = false }
        }
        .sheet(isPresented: $isReviewingConsent) {
            CoachConsentView(acceptTitle: "Allow", preview: { try await model.buildCoachExport() },
                             onAccept: {
                                 isReviewingConsent = false
                                 Task { await model.acceptCoachConsent() }
                             },
                             onDecline: { isReviewingConsent = false })
        }
        #if os(macOS)
        .frame(width: 480)
        .padding()
        #else
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}
