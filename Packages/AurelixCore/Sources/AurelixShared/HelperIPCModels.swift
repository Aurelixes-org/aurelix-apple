import Foundation

public enum HelperConstants {
    public static let helperBundleIdentifier = "link.aurelixes.macos.helper"
    public static let helperPlistName = "link.aurelixes.macos.helper.plist"
    public static let appBundleIdentifier = "link.aurelixes.macos"
    public static let helperVersion = "1.0.0"
}

public enum HelperDaemonInstallState: String, Codable, Sendable, Equatable {
    case notRegistered
    case enabled
    case requiresApproval
    case notFound

    public var displayName: String {
        switch self {
        case .notRegistered: return "Not Installed"
        case .enabled: return "Installed & Active"
        case .requiresApproval: return "Requires Approval in System Settings"
        case .notFound: return "Helper Plist Not Bundled"
        }
    }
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
    public let mihomoRunning: Bool
    public let mihomoPid: Int32?
    public let mihomoSocketPath: String?
    public let errorMessage: String?

    public init(
        ok: Bool,
        helperVersion: String = HelperConstants.helperVersion,
        mihomoRunning: Bool = false,
        mihomoPid: Int32? = nil,
        mihomoSocketPath: String? = nil,
        errorMessage: String? = nil
    ) {
        self.ok = ok
        self.helperVersion = helperVersion
        self.mihomoRunning = mihomoRunning
        self.mihomoPid = mihomoPid
        self.mihomoSocketPath = mihomoSocketPath
        self.errorMessage = errorMessage
    }
}
