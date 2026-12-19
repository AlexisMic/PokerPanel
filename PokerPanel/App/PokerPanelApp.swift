import SwiftData
import SwiftUI

@main
struct PokerPanelApp: App {
    let container: ModelContainer

    init() {
        do {
            container = try PokerPanelStore.makeContainer()
        } catch {
            fatalError("Não foi possível abrir o banco do PokerPanel: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .modelContainer(container)
    }
}
