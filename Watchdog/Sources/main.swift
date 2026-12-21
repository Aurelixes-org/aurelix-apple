import AurelixShared
import Darwin
import Foundation
import MihomoCore
import SystemProxyCore

/// Lightweight, unprivileged crash-recovery watchdog (`Contents/Helpers/aurelix-watchdog`).
///
/// Launched on demand when Aurelix enables System Proxy or TUN DNS:
/// 1. First invocation immediately re-spawns itself with `--detached` (inheriting `STDIN_FILENO`)
///    and exits `0` so the running watchdog is reparented to `launchd` (`PPID = 1`).
/// 2. The detached watchdog calls `setsid()`, ignores `SIGTERM`/`SIGINT`/`SIGHUP`/`SIGPIPE`,
///    and blocks with 0% CPU until the parent Aurelix process exits:
///    - If the parent sends `'C'` on stdin before closing, the disarm was intentional -> exit immediately.
///    - If the parent dies abnormally (Crash, `SIGKILL`, Force Quit, Xcode Stop), stdin hits EOF
///      and/or `EVFILT_PROC` `NOTE_EXIT` fires -> watchdog restores system proxy (HTTP/HTTPS/SOCKS/bypass),
///      restores TUN DNS, flushes DNS cache, terminates any orphan user-mode Mihomo process, and exits.
final class WatchdogCoordinator: @unchecked Sendable {
    private let parentPID: pid_t
    private let paths: AppPaths
    private let lock = NSLock()
    private var handled = false
    private var procSource: DispatchSourceProcess?

    init(parentPID: pid_t, paths: AppPaths) {
        self.parentPID = parentPID
        self.paths = paths
    }

    func run() -> Never {
        // Detach into our own session and ignore termination signals so parent cleanup /
        // Xcode Stop never interrupts recovery mid-flight. Deliberate disarm uses 'C' on stdin.
        _ = setsid()
        signal(SIGTERM, SIG_IGN)
        signal(SIGINT, SIG_IGN)
        signal(SIGHUP, SIG_IGN)
        signal(SIGPIPE, SIG_IGN)

        appendLog("armed pid=\(getpid()) ppid=\(getppid()) parent=\(parentPID)")

        let procQueue = DispatchQueue(label: "link.aurelixes.macos.watchdog.proc", qos: .utility)
        let pipeQueue = DispatchQueue(label: "link.aurelixes.macos.watchdog.pipe", qos: .utility)

        // 1. Primary trigger: monitor parent PID exit via kernel EVFILT_PROC (NOTE_EXIT).
        let source = DispatchSource.makeProcessSource(
            identifier: parentPID,
            eventMask: .exit,
            queue: procQueue
        )
        source.setEventHandler { [weak self] in
            self?.handleParentExit(cancelled: false, reason: "proc_exit")
        }
        procSource = source
        source.resume()

        // 2. Secondary trigger + explicit disarm channel: blocking read on its own queue.
        pipeQueue.async { [weak self] in
            var byte: UInt8 = 0
            while true {
                let n = read(STDIN_FILENO, &byte, 1)
                if n > 0 {
                    if byte == 0x43 { // 'C' = deliberate disarm
                        self?.handleParentExit(cancelled: true, reason: "disarm_c")
                        return
                    }
                    continue
                }
                if n == 0 {
                    // EOF without 'C': parent process exited or closed the pipe unexpectedly.
                    self?.handleParentExit(cancelled: false, reason: "pipe_eof")
                    return
                }
                if errno == EINTR {
                    continue
                }
                // Pipe unreadable; fall back to procSource.
                return
            }
        }

        // Guard against race where parent already exited before we attached procSource.
        if kill(parentPID, 0) == -1 && errno == ESRCH {
            handleParentExit(cancelled: false, reason: "parent_already_gone")
        }

        dispatchMain()
    }

    private func handleParentExit(cancelled: Bool, reason: String) {
        lock.lock()
        if handled {
            lock.unlock()
            return
        }
        handled = true
        lock.unlock()

        if cancelled {
            appendLog("disarmed reason=\(reason)")
            exit(0)
        }

        appendLog("triggered reason=\(reason) parent=\(parentPID)")

        // Brief grace window: if the parent was exiting normally, let AppDelegate finish
        // its synchronous cleanup and remove the snapshot files so we don't duplicate work.
        usleep(150_000)

        let backend = MacOSNetworkSetupBackend()
        let restoredProxy = SystemProxyManager.restoreSynchronouslyIfNeeded(
            paths: paths,
            backend: backend,
            onlyIfMatchingApplied: true
        )
        let restoredDNS = SystemProxyManager.restoreTunDNSSynchronouslyIfNeeded(
            paths: paths,
            backend: backend,
            onlyIfMatchingApplied: true
        )
        if restoredDNS {
            backend.flushDNSCache()
        }
        MihomoProcessManager.terminateOrphanSynchronously(paths: paths)
        appendLog("completed restoredProxy=\(restoredProxy) restoredDNS=\(restoredDNS)")
        exit(0)
    }

    private func appendLog(_ message: String) {
        let logURL = paths.applicationSupportDirectory.appendingPathComponent("watchdog.log", isDirectory: false)
        let timestamp = ISO8601DateFormatter().string(from: Date())
        let line = "[\(timestamp)] \(message)\n"
        guard let data = line.data(using: .utf8) else { return }

        if FileManager.default.fileExists(atPath: logURL.path),
           let handle = try? FileHandle(forWritingTo: logURL) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        } else {
            try? data.write(to: logURL, options: .atomic)
        }
    }
}

private struct WatchdogConfig {
    let parentPID: pid_t
    let paths: AppPaths
    let detached: Bool
}

private func parseArguments() -> WatchdogConfig? {
    let args = CommandLine.arguments
    var parentPID: pid_t?
    var appSupportPath: String?
    var userSocketPath: String?
    var detached = false

    var index = 1
    while index < args.count {
        switch args[index] {
        case "--detached":
            detached = true
            index += 1
        case "--parent-pid" where index + 1 < args.count:
            if let parsed = Int32(args[index + 1]), parsed > 1 {
                parentPID = pid_t(parsed)
            }
            index += 2
        case "--app-support" where index + 1 < args.count:
            appSupportPath = args[index + 1]
            index += 2
        case "--user-socket" where index + 1 < args.count:
            userSocketPath = args[index + 1]
            index += 2
        default:
            index += 1
        }
    }

    guard let pid = parentPID else {
        return nil
    }

    let appSupportURL = appSupportPath.map { URL(fileURLWithPath: $0, isDirectory: true) }
    let paths = AppPaths(
        applicationSupportDirectory: appSupportURL,
        userSocketPath: userSocketPath
    )
    return WatchdogConfig(parentPID: pid, paths: paths, detached: detached)
}

guard let config = parseArguments() else {
    fputs("Usage: aurelix-watchdog [--detached] --parent-pid <pid> [--app-support <dir>] [--user-socket <path>]\n", stderr)
    exit(2)
}

if !config.detached {
    // Re-spawn ourselves as a detached grandchild inheriting STDIN_FILENO, then exit immediately
    // so the grandchild is reparented to launchd (PPID = 1) outside Xcode/parent process trees.
    let child = Process()
    child.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
    child.arguments = ["--detached"] + Array(CommandLine.arguments.dropFirst())
    child.standardInput = FileHandle.standardInput
    child.standardOutput = FileHandle.nullDevice
    child.standardError = FileHandle.nullDevice
    do {
        try child.run()
        exit(0)
    } catch {
        // Fall back to running directly if re-spawn fails.
    }
}

let coordinator = WatchdogCoordinator(parentPID: config.parentPID, paths: config.paths)
coordinator.run()
