import Foundation

public struct AppPaths: Sendable {
    public let applicationSupportDirectory: URL
    public let profilesDirectory: URL
    public let profilesIndexFile: URL
    public let runtimeConfigFile: URL
    public let customRulesFile: URL
    public let pidFile: URL
    public let proxySnapshotFile: URL
    public let tunDNSSnapshotFile: URL
    public let userSocketPath: String
    public let privilegedSocketPath: String
    public let helperSocketPath: String

    public init(
        applicationSupportDirectory: URL? = nil,
        userSocketPath: String? = nil,
        privilegedSocketPath: String? = nil,
        helperSocketPath: String? = nil
    ) {
        let baseDir: URL
        if let applicationSupportDirectory {
            baseDir = applicationSupportDirectory
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
            baseDir = appSupport.appendingPathComponent("Aurelix", isDirectory: true)
        }

        self.applicationSupportDirectory = baseDir
        self.profilesDirectory = baseDir.appendingPathComponent("profiles", isDirectory: true)
        self.profilesIndexFile = self.profilesDirectory.appendingPathComponent("index.json", isDirectory: false)
        self.runtimeConfigFile = baseDir.appendingPathComponent("config.runtime.yaml", isDirectory: false)
        self.customRulesFile = baseDir.appendingPathComponent("custom_rules.json", isDirectory: false)
        self.pidFile = baseDir.appendingPathComponent("mihomo.pid", isDirectory: false)
        self.proxySnapshotFile = baseDir.appendingPathComponent("proxy_snapshot.json", isDirectory: false)
        self.tunDNSSnapshotFile = baseDir.appendingPathComponent("tun_dns_snapshot.json", isDirectory: false)
        // Keep UDS paths short (< 104 bytes macOS sockaddr_un.sun_path limit).
        self.userSocketPath = userSocketPath ?? "/tmp/aurelix-core-\(getuid()).sock"
        self.privilegedSocketPath = privilegedSocketPath ?? "/var/run/aurelix-core.sock"
        self.helperSocketPath = helperSocketPath ?? "/var/run/aurelix-helper.sock"
    }

    public static let `default` = AppPaths()

    public func ensureDirectoriesExist() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: applicationSupportDirectory, withIntermediateDirectories: true)
        try fm.createDirectory(at: profilesDirectory, withIntermediateDirectories: true)
    }

    /// Resolves the bundled Mihomo Universal Binary (`Contents/Helpers/aurelix-core`,
    /// with legacy `Contents/Helpers/mihomo` and `AURELIX_MIHOMO_BIN` env var fallbacks).
    public static func resolveMihomoBinaryURL(bundle: Bundle = .main) -> URL? {
        if let envPath = ProcessInfo.processInfo.environment["AURELIX_MIHOMO_BIN"],
           !envPath.isEmpty,
           FileManager.default.isExecutableFile(atPath: envPath) {
            return URL(fileURLWithPath: envPath)
        }

        let helpersDir = bundle.bundleURL
            .appendingPathComponent("Contents", isDirectory: true)
            .appendingPathComponent("Helpers", isDirectory: true)

        for binaryName in ["aurelix-core", "mihomo"] {
            let candidate = helpersDir.appendingPathComponent(binaryName, isDirectory: false)
            if FileManager.default.isExecutableFile(atPath: candidate.path) {
                return candidate
            }
        }

        for resourceName in ["aurelix-core", "mihomo"] {
            if let resourceBinary = bundle.url(forResource: resourceName, withExtension: nil),
               FileManager.default.isExecutableFile(atPath: resourceBinary.path) {
                return resourceBinary
            }
        }

        return nil
    }

    /// Resolves the bundled proxy watchdog binary (`Contents/Helpers/aurelix-watchdog`,
    /// with `AURELIX_WATCHDOG_BIN` env var fallback for tests/development).
    public static func resolveWatchdogBinaryURL(bundle: Bundle = .main) -> URL? {
        if let envPath = ProcessInfo.processInfo.environment["AURELIX_WATCHDOG_BIN"],
           !envPath.isEmpty,
           FileManager.default.isExecutableFile(atPath: envPath) {
            return URL(fileURLWithPath: envPath)
        }

        let candidate = bundle.bundleURL
            .appendingPathComponent("Contents", isDirectory: true)
            .appendingPathComponent("Helpers", isDirectory: true)
            .appendingPathComponent("aurelix-watchdog", isDirectory: false)
        if FileManager.default.isExecutableFile(atPath: candidate.path) {
            return candidate
        }

        return nil
    }
}
