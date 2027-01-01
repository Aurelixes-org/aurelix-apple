import AurelixShared
import CryptoKit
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

/// Manages installation, status, upgrade detection, and removal of the privileged
/// `link.aurelixes.macos.helper` LaunchDaemon using macOS's native administrator
/// authorization dialog (Touch ID / password).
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

    /// Synchronous quick status check based on LaunchDaemon registration and installed binary hash.
    /// Does NOT require `/var/run/aurelix-helper.sock` to already exist so post-reboot launchd warm-up
    /// is never misclassified as "Not Installed".
    public func status() -> HelperDaemonInstallState {
        let fm = FileManager.default
        if fm.fileExists(atPath: Self.installedPlistPath) {
            if installedBinaryMatchesBundled() == false {
                return .needsUpdate
            }
            return .enabled
        }

        if SMAppService.daemon(plistName: plistName).status == .enabled {
            return .enabled
        }

        return .notRegistered
    }

    /// Active compatibility probe combining binary hash verification and a live IPC `ping`
    /// (with transient backoff retries) to detect outdated / protocol-incompatible daemons.
    public func probeStatus(using client: PrivilegedHelperClient) async -> HelperDaemonInstallState {
        let quickState = status()
        guard quickState == .enabled else {
            return quickState
        }

        do {
            _ = try await client.checkCompatibility()
            return .enabled
        } catch PrivilegedHelperError.protocolIncompatible, PrivilegedHelperError.decodingFailed {
            return .needsUpdate
        } catch PrivilegedHelperError.helperRejected(let message) {
            if message.localizedCaseInsensitiveContains("SecCodeCheckValidity")
                || message.localizedCaseInsensitiveContains("Invalid IPC JSON")
                || message.localizedCaseInsensitiveContains("Invalid Mihomo helper binary path") {
                return .needsUpdate
            }
            return .enabled
        } catch {
            // Daemon plist is installed; if launchd does not currently have the job loaded
            // (e.g. an interrupted previous install), surface `.needsUpdate` so clicking Connect
            // triggers one-click in-place recovery instead of failing with socket-not-found.
            if installedBinaryMatchesBundled() == false {
                return .needsUpdate
            }
            if !Self.isLaunchDaemonLoaded(label: HelperConstants.helperBundleIdentifier) {
                return .needsUpdate
            }
            return .enabled
        }
    }

    /// Returns `false` when both the installed Helper binary and the app's bundled Helper binary
    /// are readable and their SHA-256 digests differ; returns `nil` when comparison is unavailable.
    public func installedBinaryMatchesBundled() -> Bool? {
        guard let bundledURL = resolveBundledHelperBinaryURL() else {
            return nil
        }
        let installedURL = URL(fileURLWithPath: Self.installedBinaryPath)
        guard FileManager.default.isReadableFile(atPath: installedURL.path),
              let bundledDigest = Self.sha256Digest(ofFileAt: bundledURL),
              let installedDigest = Self.sha256Digest(ofFileAt: installedURL) else {
            return nil
        }
        return bundledDigest == installedDigest
    }

    /// Prompts the user with the native macOS Touch ID / Administrator Password dialog,
    /// installs (or upgrades in place) `link.aurelixes.macos.helper` into `/Library/LaunchDaemons/`,
    /// starts it immediately, and verifies IPC protocol readiness.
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
        let helperSock = Self.shellSingleQuoted(helperSocketPath)
        let mihomoSock = Self.shellSingleQuoted(AppPaths.default.privilegedSocketPath)

        let shellCommand = [
            "mkdir -p /Library/PrivilegedHelperTools /Library/LaunchDaemons",
            "old_pid=$(launchctl print system/\(label) 2>/dev/null | awk '/^[[:space:]]*pid = / { print $3; exit }')",
            "{ launchctl bootout system/\(label) 2>/dev/null || true; }",
            // Wait until launchd finishes removing the old service (avoiding bootstrap error 37).
            // Legacy helpers before v1.1.1 dropped their SIGTERM source and stall for launchd's 5s
            // exit timeout, so after a 0.8s graceful window send SIGKILL to the exact old PID.
            "{ i=0; while launchctl print system/\(label) >/dev/null 2>&1 && [ $i -lt 40 ]; do if [ $i -eq 4 ] && [ -n \"$old_pid\" ]; then kill -9 \"$old_pid\" 2>/dev/null || true; fi; sleep 0.2; i=$((i+1)); done; }",
            "rm -f \(helperSock) \(mihomoSock)",
            "cp -f \(srcBin) \(dstBin)",
            "chown root:wheel \(dstBin)",
            "chmod 755 \(dstBin)",
            "cp -f \(srcPlist) \(dstPlist)",
            "chown root:wheel \(dstPlist)",
            "chmod 644 \(dstPlist)",
            "{ launchctl enable system/\(label) 2>/dev/null || true; }",
            "{ j=0; until launchctl bootstrap system \(dstPlist); do j=$((j+1)); [ $j -ge 10 ] && exit 1; sleep 0.3; done; }",
            // Start without `-k` so we never SIGTERM the freshly bootstrapped daemon and trigger
            // launchd's restart throttle.
            "{ launchctl kickstart system/\(label) 2>/dev/null || true; }",
        ].joined(separator: " && ")

        try await Self.runElevatedShellScript(shellCommand)

        // Wait for the newly installed helper daemon to listen and pass protocol verification.
        let probeClient = PrivilegedHelperClient(
            socketPath: helperSocketPath,
            retryDelaysNanoseconds: []
        )
        let deadline = Date().addingTimeInterval(AppDefaults.Timing.helperInstallReadyTimeoutSeconds)
        while Date() < deadline {
            if FileManager.default.fileExists(atPath: helperSocketPath),
               (try? await probeClient.checkCompatibility(timeout: 1.5, retryOnTransientFailure: false)) != nil {
                return .enabled
            }
            try await Task.sleep(nanoseconds: 150_000_000)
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
            "old_pid=$(launchctl print system/\(label) 2>/dev/null | awk '/^[[:space:]]*pid = / { print $3; exit }')",
            "{ launchctl bootout system/\(label) 2>/dev/null || true; }",
            "{ i=0; while launchctl print system/\(label) >/dev/null 2>&1 && [ $i -lt 25 ]; do if [ $i -eq 4 ] && [ -n \"$old_pid\" ]; then kill -9 \"$old_pid\" 2>/dev/null || true; fi; sleep 0.2; i=$((i+1)); done; }",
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

    private static func sha256Digest(ofFileAt url: URL) -> SHA256.Digest? {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else {
            return nil
        }
        return SHA256.hash(data: data)
    }

    private static func isLaunchDaemonLoaded(label: String) -> Bool {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        proc.arguments = ["print", "system/\(label)"]
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            proc.waitUntilExit()
            return proc.terminationStatus == 0
        } catch {
            // If launchctl cannot be invoked for any reason, avoid falsely marking unloaded.
            return true
        }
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
            <key>ThrottleInterval</key>
            <integer>1</integer>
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
