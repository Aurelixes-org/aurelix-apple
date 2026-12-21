import AurelixShared
import Foundation

/// Manages an on-demand, unprivileged `aurelix-watchdog` process (reparented to `launchd`, PPID = 1)
/// that monitors the main Aurelix app and immediately restores system proxy / TUN DNS / orphan
/// user-mode Mihomo if the main app crashes or is killed (`SIGKILL` / Force Quit / Xcode Stop).
public final class ProxyWatchdogController: @unchecked Sendable {
    public static let shared = ProxyWatchdogController()

    private let lock = NSLock()
    private var controlWriteHandle: FileHandle?
    private var armedAppSupportPath: String?

    public init() {}

    /// Ensures a detached watchdog process is running for the given `AppPaths`.
    /// Safe to call repeatedly; if already armed for the same paths, this is a no-op.
    public func arm(paths: AppPaths = .default, binaryURL: URL? = nil) {
        lock.lock()
        if controlWriteHandle != nil, armedAppSupportPath == paths.applicationSupportDirectory.path {
            lock.unlock()
            return
        }
        lock.unlock()

        guard let executableURL = binaryURL ?? AppPaths.resolveWatchdogBinaryURL() else {
            return
        }

        let pipe = Pipe()
        let proc = Process()
        proc.executableURL = executableURL
        proc.arguments = [
            "--parent-pid", "\(getpid())",
            "--app-support", paths.applicationSupportDirectory.path,
            "--user-socket", paths.userSocketPath,
        ]
        proc.standardInput = pipe.fileHandleForReading
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice

        do {
            try proc.run()
        } catch {
            try? pipe.fileHandleForReading.close()
            try? pipe.fileHandleForWriting.close()
            return
        }

        // The immediate launcher exits right after spawning the detached grandchild (PPID = 1).
        // Wait briefly to reap it cleanly so no zombie process is left behind.
        proc.waitUntilExit()

        // Parent only keeps the write end open; closing it on crash/SIGKILL signals EOF to the watchdog.
        try? pipe.fileHandleForReading.close()

        var previousHandle: FileHandle?

        lock.lock()
        previousHandle = controlWriteHandle
        controlWriteHandle = pipe.fileHandleForWriting
        armedAppSupportPath = paths.applicationSupportDirectory.path
        lock.unlock()

        if let previousHandle {
            try? previousHandle.write(contentsOf: Data([0x43])) // 'C' = cancel
            try? previousHandle.close()
        }
    }

    /// Cleanly cancels the running watchdog (e.g. when both System Proxy and TUN DNS are disabled
    /// or during normal app termination after synchronous cleanup has finished).
    public func disarm() {
        lock.lock()
        let handle = controlWriteHandle
        controlWriteHandle = nil
        armedAppSupportPath = nil
        lock.unlock()

        if let handle {
            // Send 'C' so the detached watchdog knows this is a deliberate disarm, not a parent crash.
            try? handle.write(contentsOf: Data([0x43]))
            try? handle.close()
        }
    }

    /// Disarms the watchdog only when neither a proxy snapshot nor a TUN DNS snapshot remains on disk.
    public func disarmIfIdle(paths: AppPaths = .default) {
        let fm = FileManager.default
        let hasProxySnapshot = fm.fileExists(atPath: paths.proxySnapshotFile.path)
        let hasDNSSnapshot = fm.fileExists(atPath: paths.tunDNSSnapshotFile.path)
        if !hasProxySnapshot && !hasDNSSnapshot {
            disarm()
        }
    }
}
