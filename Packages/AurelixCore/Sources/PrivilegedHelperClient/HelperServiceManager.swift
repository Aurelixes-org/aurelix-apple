import AurelixShared
import Foundation
import ServiceManagement

public enum HelperServiceInstallError: LocalizedError, Sendable, Equatable {
    case bundledHelperMissing(String)
    case userCancelled
    case privilegedCommandFailed(String)
    case daemonDidNotStart

    public var errorDescription: String? {
        switch self {
        case .bundledHelperMissing(let path):
            return "Bundled network service binary was not found at \(path)."
        case .userCancelled:
            return "Authorization was cancelled."
        case .privilegedCommandFailed(let message):
            return message.isEmpty ? "Administrator authorization failed." : message
        case .daemonDidNotStart:
            return "The network service was installed, but did not become ready in time."
        }
    }
}

/// Manages installation, status, and removal of the privileged `link.aurelixes.macos.helper`
/// LaunchDaemon using macOS's native administrator authorization dialog (Touch ID / password).
public struct HelperServiceManager: Sendable {
    public let plistName: String
    public let helperSocketPath: String

    private static let installedBinaryPath = "/Library/PrivilegedHelperTools/\(HelperConstants.helperBundleIdentifier)"
    private static let installedPlistPath = "/Library/LaunchDaemons/\(HelperConstants.helperPlistName)"

    public init(
        plistName: String = HelperConstants.helperPlistName,
        helperSocketPath: String = AppPaths.default.helperSocketPath
    ) {
        self.plistName = plistName
        self.helperSocketPath = helperSocketPath
    }

    public func status() -> HelperDaemonInstallState {
        let fm = FileManager.default
        if fm.fileExists(atPath: Self.installedPlistPath),
           fm.fileExists(atPath: helperSocketPath) {
            return .enabled
        }

        if SMAppService.daemon(plistName: plistName).status == .enabled {
            return .enabled
        }

        return .notRegistered
    }

    /// Prompts the user with the native macOS Touch ID / Administrator Password dialog,
    /// installs `link.aurelixes.macos.helper` into `/Library/LaunchDaemons/`, and starts it immediately.
    public func install() async throws -> HelperDaemonInstallState {
        guard let bundledBinaryURL = resolveBundledHelperBinaryURL() else {
            let expected = Bundle.main.bundleURL
                .appendingPathComponent("Contents/Library/LaunchDaemons/\(HelperConstants.helperBundleIdentifier)")
                .path
            throw HelperServiceInstallError.bundledHelperMissing(expected)
        }

        // Clear any legacy SMAppService pending-approval entry so System Settings stays clean.
        try? await SMAppService.daemon(plistName: plistName).unregister()

        let tempPlistURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(HelperConstants.helperBundleIdentifier)-\(UUID().uuidString).plist")
        let plistContent = Self.launchDaemonPlistXML()
        try plistContent.write(to: tempPlistURL, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: tempPlistURL) }

        let label = HelperConstants.helperBundleIdentifier
        let srcBin = Self.shellSingleQuoted(bundledBinaryURL.path)
        let dstBin = Self.shellSingleQuoted(Self.installedBinaryPath)
        let srcPlist = Self.shellSingleQuoted(tempPlistURL.path)
        let dstPlist = Self.shellSingleQuoted(Self.installedPlistPath)

        let shellCommand = [
            "mkdir -p /Library/PrivilegedHelperTools /Library/LaunchDaemons",
            "launchctl bootout system/\(label) 2>/dev/null || true",
            "cp -f \(srcBin) \(dstBin)",
            "chown root:wheel \(dstBin) && chmod 755 \(dstBin)",
            "cp -f \(srcPlist) \(dstPlist)",
            "chown root:wheel \(dstPlist) && chmod 644 \(dstPlist)",
            "launchctl bootstrap system \(dstPlist)",
            "launchctl enable system/\(label) 2>/dev/null || true",
            "launchctl kickstart -k system/\(label) 2>/dev/null || true",
        ].joined(separator: " && ")

        try await Self.runElevatedShellScript(shellCommand)

        // Wait briefly for the root helper daemon to create its UDS socket.
        let deadline = Date().addingTimeInterval(3.5)
        while Date() < deadline {
            if FileManager.default.fileExists(atPath: helperSocketPath) {
                return .enabled
            }
            try await Task.sleep(nanoseconds: 120_000_000)
        }

        throw HelperServiceInstallError.daemonDidNotStart
    }

    public func uninstall() async throws -> HelperDaemonInstallState {
        let label = HelperConstants.helperBundleIdentifier
        let dstBin = Self.shellSingleQuoted(Self.installedBinaryPath)
        let dstPlist = Self.shellSingleQuoted(Self.installedPlistPath)
        let helperSock = Self.shellSingleQuoted(helperSocketPath)
        let mihomoSock = Self.shellSingleQuoted(AppPaths.default.privilegedSocketPath)

        let shellCommand = [
            "launchctl bootout system/\(label) 2>/dev/null || true",
            "rm -f \(dstPlist) \(dstBin) \(helperSock) \(mihomoSock)",
        ].joined(separator: " && ")

        try await Self.runElevatedShellScript(shellCommand)
        try? await SMAppService.daemon(plistName: plistName).unregister()
        return status()
    }

    public func openSystemSettingsLoginItems() {
        SMAppService.openSystemSettingsLoginItems()
    }

    // MARK: - Internals

    private func resolveBundledHelperBinaryURL() -> URL? {
        let fm = FileManager.default
        let candidates: [URL] = [
            Bundle.main.bundleURL
                .appendingPathComponent("Contents/Library/LaunchDaemons/\(HelperConstants.helperBundleIdentifier)"),
            Bundle.main.bundleURL
                .appendingPathComponent("Contents/Helpers/\(HelperConstants.helperBundleIdentifier)"),
        ]
        return candidates.first { fm.isExecutableFile(atPath: $0.path) }
    }

    private static func launchDaemonPlistXML() -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>Label</key>
            <string>\(HelperConstants.helperBundleIdentifier)</string>
            <key>ProgramArguments</key>
            <array>
                <string>\(installedBinaryPath)</string>
            </array>
            <key>RunAtLoad</key>
            <true/>
            <key>KeepAlive</key>
            <true/>
            <key>StandardOutPath</key>
            <string>/var/log/aurelix-helper.log</string>
            <key>StandardErrorPath</key>
            <string>/var/log/aurelix-helper.err.log</string>
        </dict>
        </plist>
        """
    }

    private static func shellSingleQuoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\"'\"'") + "'"
    }

    private static func appleScriptEscaped(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }

    private static func runElevatedShellScript(_ command: String) async throws {
        let escaped = appleScriptEscaped(command)
        let script = "do shell script \"\(escaped)\" with administrator privileges"

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
                proc.arguments = ["-e", script]

                let errPipe = Pipe()
                proc.standardError = errPipe
                proc.standardOutput = Pipe()

                do {
                    try proc.run()
                    proc.waitUntilExit()
                } catch {
                    continuation.resume(throwing: HelperServiceInstallError.privilegedCommandFailed(error.localizedDescription))
                    return
                }

                if proc.terminationStatus == 0 {
                    continuation.resume()
                    return
                }

                let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                let errText = String(data: errData, encoding: .utf8)?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

                if errText.contains("-128") || errText.localizedCaseInsensitiveContains("User canceled") {
                    continuation.resume(throwing: HelperServiceInstallError.userCancelled)
                } else {
                    continuation.resume(throwing: HelperServiceInstallError.privilegedCommandFailed(errText))
                }
            }
        }
    }
}
