import Foundation
#if os(macOS)
import Security
#endif

/// Confere se o binário foi assinado com a capability iCloud > CloudKit antes de abrir o container com sync.
///
/// Sem o entitlement, `ModelContainer(... cloudKitDatabase: .private(...))` NÃO lança erro: o init volta normal e
/// o `NSCloudKitMirroringDelegate` cria o `CKContainer` numa fila de background, onde o CloudKit derruba o processo
/// com trap (`EXC_BREAKPOINT` numa thread secundária). Por isso a checagem tem de vir antes.
enum CloudKitEntitlement {
    static let servicesKey = "com.apple.developer.icloud-services"
    static let containersKey = "com.apple.developer.icloud-container-identifiers"

    enum Status: Equatable {
        case entitled
        /// Falta a capability; o texto vai para os ajustes.
        case missing(String)
        /// Não deu para ler os entitlements (iOS sem provisioning embutido, ex.: simulador). Tenta abrir.
        case unknown
    }

    /// Regra pura, testável: precisa de "CloudKit" em `icloud-services` e do container em `icloud-container-identifiers`.
    static func status(services: Any?, containers: Any?, containerID: String) -> Status {
        // Provisioning profiles costumam trazer "*" (string) em icloud-services.
        let services = services as? [String] ?? (services as? String).map { [$0] } ?? []
        let containers = containers as? [String] ?? []
        guard services.contains(where: { $0 == "*" || $0 == "CloudKit" || $0 == "CloudKit-Anonymous" }) else {
            return .missing(String(localized: "this build isn't signed with the iCloud (CloudKit) capability"))
        }
        guard containers.contains(containerID) else {
            return .missing(String(localized: "this build isn't signed for the iCloud container \(containerID)"))
        }
        return .entitled
    }

    /// Status do processo atual.
    static func current(containerID: String = PokerPanelStore.cloudKitContainerID) -> Status {
        #if os(macOS)
        guard let task = SecTaskCreateFromSelf(nil) else { return .unknown }
        let services = SecTaskCopyValueForEntitlement(task, servicesKey as CFString, nil)
        let containers = SecTaskCopyValueForEntitlement(task, containersKey as CFString, nil)
        return status(services: services, containers: containers, containerID: containerID)
        #else
        guard let entitlements = provisioningEntitlements() else { return .unknown }
        return status(services: entitlements[servicesKey], containers: entitlements[containersKey], containerID: containerID)
        #endif
    }

    struct MissingError: LocalizedError {
        let reason: String
        var errorDescription: String? { reason }
    }

    #if !os(macOS)
    /// Entitlements do `embedded.mobileprovision` (só existe em build de aparelho). O provisioning é um CMS
    /// com o plist em texto no meio; basta recortar `<plist>...</plist>`.
    private static func provisioningEntitlements() -> [String: Any]? {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let start = data.range(of: Data("<plist".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
              let plist = try? PropertyListSerialization.propertyList(
                  from: data[start.lowerBound..<end.upperBound], format: nil
              ) as? [String: Any]
        else { return nil }
        return plist["Entitlements"] as? [String: Any]
    }
    #endif
}
