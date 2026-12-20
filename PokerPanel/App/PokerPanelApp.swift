import SwiftData
import SwiftUI

@main
struct PokerPanelApp: App {
    let container: ModelContainer
    @State private var model: AppModel

    init() {
        let syncRequested = UserDefaults.standard.bool(forKey: AppModel.syncKey)
        var syncError: String?
        var cloudContainer: ModelContainer?
        if syncRequested {
            do {
                cloudContainer = try PokerPanelStore.makeContainer(cloudSync: true)
            } catch {
                // Sem a capability iCloud/CloudKit (ou sem conta iCloud): abre local e mostra o motivo nos ajustes.
                syncError = String(localized: "iCloud unavailable, using this device only: \(error.localizedDescription)")
            }
        }
        let container: ModelContainer
        if let cloudContainer {
            container = cloudContainer
        } else {
            do {
                container = try PokerPanelStore.makeContainer()
            } catch {
                fatalError("Não foi possível abrir o banco do PokerPanel: \(error)")
            }
        }
        self.container = container
        _model = State(initialValue: AppModel(container: container, syncActive: cloudContainer != nil, syncError: syncError))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .task { await model.start() }
        }
        .modelContainer(container)
        .commands {
            CommandGroup(after: .newItem) {
                ImportCommand(model: model)
            }
        }
        #if os(macOS)
        Settings {
            SettingsView()
                .environment(model)
        }
        #endif
    }
}
