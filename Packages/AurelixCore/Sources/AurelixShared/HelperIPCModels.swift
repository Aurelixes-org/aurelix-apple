import Foundation

public enum HelperConstants {
    public static let helperBundleIdentifier = "link.aurelixes.macos.helper"
    public static let helperPlistName = "link.aurelixes.macos.helper.plist"
    public static let appBundleIdentifier = "link.aurelixes.macos"
    /// Monotonically incremented whenever Helper IPC schema or daemon behavior requires an in-place upgrade.
    public static let protocolVersion: Int = 2
    public static let helperVersion = "1.1.1"
}

public enum HelperDaemonInstallState: String, Codable, Sendable, Equatable {
    case notRegistered
    case enabled
    case needsUpdate
    case requiresApproval
    case notFound

    public var displayName: String {
        switch self {
        case .notRegistered: return "Not Installed"
        case .enabled: return "Installed & Active"
        case .needsUpdate: return "Update Required"
        case .requiresApproval: return "Requires Approval in System Settings"
        case .notFound: return "Helper Plist Not Bundled"
        }
    }
}

public enum HelperIPCErrorCode: String, Codable, Sendable, Equatable {
    case incompatibleProtocol
    case unauthorizedPeer
    case invalidRequest
    case invalidPath
    case mihomoLaunchFailed
    case mihomoExitedEarly
    case mihomoStartupTimeout
    case unknown
}

public enum HelperIPCCommand: String, Codable, Sendable {
    case ping
    case status
    case startMihomo
    case stopMihomo
}

public struct HelperIPCRequest: Codable, Sendable, Equatable {
    public let command: HelperIPCCommand
    public let binaryPath: String?
    public let configPath: String?
    public let workingDirectory: String?
    public let mihomoSocketPath: String?

    public init(
        command: HelperIPCCommand,
        binaryPath: String? = nil,
        configPath: String? = nil,
        workingDirectory: String? = nil,
        mihomoSocketPath: String? = nil
    ) {
        self.command = command
        self.binaryPath = binaryPath
        self.configPath = configPath
        self.workingDirectory = workingDirectory
        self.mihomoSocketPath = mihomoSocketPath
    }
}

public struct HelperIPCResponse: Codable, Sendable, Equatable {
    public let ok: Bool
    public let helperVersion: String
    /// Optional for backward compatibility when decoding responses from legacy `1.0.0` helpers.
    public let protocolVersion: Int?
    public let mihomoRunning: Bool
    public let mihomoPid: Int32?
    public let mihomoSocketPath: String?
    public let errorMessage: String?
    public let errorCode: HelperIPCErrorCode?

    public init(
        ok: Bool,
        helperVersion: String = HelperConstants.helperVersion,
        protocolVersion: Int? = HelperConstants.protocolVersion,
        mihomoRunning: Bool = false,
        mihomoPid: Int32? = nil,
        mihomoSocketPath: String? = nil,
        errorMessage: String? = nil,
        errorCode: HelperIPCErrorCode? = nil
    ) {
        self.ok = ok
        self.helperVersion = helperVersion
        self.protocolVersion = protocolVersion
        self.mihomoRunning = mihomoRunning
        self.mihomoPid = mihomoPid
        self.mihomoSocketPath = mihomoSocketPath
        self.errorMessage = errorMessage
        self.errorCode = errorCode
    }
}
