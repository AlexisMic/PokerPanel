import Foundation
import Testing
@testable import PokerPanel

@Suite("Carregamento inicial da biblioteca")
@MainActor
struct LibraryLoadingTests {
    /// Antes do primeiro `refresh()` a UI não pode concluir que o banco está vazio.
    @Test func libraryIsNotLoadedUntilFirstRefreshFinishes() async throws {
        let container = try PokerPanelStore.makeContainer(inMemory: true)
        let model = AppModel(container: container)
        #expect(!model.hasLoadedLibrary)
        #expect(model.totalHands == 0)

        await model.refresh()

        #expect(model.hasLoadedLibrary)
        #expect(model.totalHands == 0)
    }
}
