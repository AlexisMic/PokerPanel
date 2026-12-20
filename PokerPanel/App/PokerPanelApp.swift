import SwiftData
import SwiftUI

@main
struct PokerPanelApp: App {
    let container: ModelContainer
    @State private var model: AppModel

    init() {
        let container: ModelContainer
        do {
            container = try PokerPanelStore.makeContainer()
        } catch {
            fatalError("Não foi possível abrir o banco do PokerPanel: \(error)")
        }
        self.container = container
        _model = State(initialValue: AppModel(container: container))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .task { await model.start() }
        }
        .modelContainer(container)
        Settings {
            SettingsView()
                .environment(model)
        }
        .commands {
            CommandGroup(after: .newItem) {
                ImportCommand(model: model)
            }
        }
    }
}
