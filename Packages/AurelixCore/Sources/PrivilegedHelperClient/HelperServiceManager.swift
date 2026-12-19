import AurelixShared
import Foundation
import ServiceManagement

/// Manages registration and status of the privileged `SMAppService.daemon`
/// (`link.aurelixes.macos.helper.plist`) on macOS 13.0+.
public struct HelperServiceManager: Sendable {
    public let plistName: String

    public init(plistName: String = HelperConstants.helperPlistName) {
        self.plistName = plistName
    }

    public func status() -> HelperDaemonInstallState {
        let service = SMAppService.daemon(plistName: plistName)
        switch service.status {
        case .enabled:
            return .enabled
        case .requiresApproval:
            return .requiresApproval
        case .notRegistered:
            return .notRegistered
        case .notFound:
            return .notFound
        @unknown default:
            return .notRegistered
        }
    }

    public func register() throws -> HelperDaemonInstallState {
        let service = SMAppService.daemon(plistName: plistName)
        try service.register()
        return status()
    }

    public func unregister() async throws -> HelperDaemonInstallState {
        let service = SMAppService.daemon(plistName: plistName)
        try await service.unregister()
        return status()
    }

    public func openSystemSettingsLoginItems() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
