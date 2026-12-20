import SwiftData
import SwiftUI

@main
struct PokerPanelApp: App {
    let container: ModelContainer?
    let storeFailure: StoreOpenFailure?
    @State private var model: AppModel?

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
        var container = cloudContainer
        var storeFailure: StoreOpenFailure?
        if container == nil {
            do {
                container = try PokerPanelStore.makeContainer()
            } catch {
                // Ex.: banco migrado por uma versão mais nova (unknownDataStoreSchema). Mostra a tela de erro,
                // sem tocar no arquivo.
                storeFailure = StoreOpenFailure(error)
            }
        }
        self.container = container
        self.storeFailure = storeFailure
        _model = State(initialValue: container.map {
            AppModel(container: $0, syncActive: cloudContainer != nil, syncError: syncError)
        })
    }

    var body: some Scene {
        WindowGroup {
            if let model, let container {
                RootView()
                    .environment(model)
                    .task { await model.start() }
                    .modelContainer(container)
            } else if let storeFailure {
                StoreErrorView(failure: storeFailure)
            }
        }
        .commands {
            CommandGroup(after: .newItem) {
                if let model {
                    ImportCommand(model: model)
                }
            }
        }
        #if os(macOS)
        Settings {
            if let model {
                SettingsView()
                    .environment(model)
            }
        }
        #endif
    }
}
