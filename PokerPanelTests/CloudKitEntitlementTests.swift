import Foundation
import SwiftData
import Testing
@testable import PokerPanel

/// Sem o entitlement do iCloud, abrir o container com CloudKit derruba o app (EXC_BREAKPOINT numa thread de
/// background) em vez de lançar erro. `makeContainer` tem de recusar antes.
@Suite("Entitlement do CloudKit")
struct CloudKitEntitlementTests {
    private let id = PokerPanelStore.cloudKitContainerID

    @Test func entitledWithCloudKitServiceAndContainer() {
        #expect(CloudKitEntitlement.status(services: ["CloudKit"], containers: [id], containerID: id) == .entitled)
        // Formato de provisioning profile: "*" como string.
        #expect(CloudKitEntitlement.status(services: "*", containers: [id], containerID: id) == .entitled)
    }

    @Test func missingWithoutServicesOrWithAnotherContainer() {
        #expect(CloudKitEntitlement.status(services: nil, containers: nil, containerID: id).isMissing)
        #expect(CloudKitEntitlement.status(services: ["CloudDocuments"], containers: [id], containerID: id).isMissing)
        #expect(CloudKitEntitlement.status(services: ["CloudKit"], containers: ["iCloud.other"], containerID: id).isMissing)
    }

    #if os(macOS)
    /// O build de Debug (assinatura "Sign to Run Locally") não tem a capability: é o cenário do crash.
    @Test func testHostWithoutCapabilityIsReportedMissing() {
        #expect(CloudKitEntitlement.current().isMissing)
    }
    #endif

    @Test func makeContainerRefusesCloudSyncWithoutEntitlement() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("PokerPanelTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("sync.store")

        #expect(throws: CloudKitEntitlement.MissingError.self) {
            try PokerPanelStore.makeContainer(url: url, cloudSync: true, entitlement: .missing("no capability"))
        }
        // O fallback local continua abrindo o mesmo arquivo.
        _ = try PokerPanelStore.makeContainer(url: url)
        // Sem sync pedido, o entitlement não importa.
        _ = try PokerPanelStore.makeContainer(url: url, cloudSync: false, entitlement: .missing("no capability"))
    }
}

private extension CloudKitEntitlement.Status {
    var isMissing: Bool { if case .missing = self { true } else { false } }
}
