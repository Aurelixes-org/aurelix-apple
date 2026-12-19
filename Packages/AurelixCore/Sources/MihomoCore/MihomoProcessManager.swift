import AurelixShared
import Darwin
import Foundation

public actor MihomoProcessManager {
    public typealias ExitHandler = @Sendable (Int32) -> Void
    public typealias OutputHandler = @Sendable (String) -> Void

    private let paths: AppPaths
    private let binaryURLProvider: @Sendable () -> URL?
    private var process: Process?
    private var isStoppingIntentionally = false
    private var onUnexpectedExit: ExitHandler?
    private var onOutput: OutputHandler?

    public init(
        paths: AppPaths = .default,
        binaryURLProvider: @escaping @Sendable () -> URL? = { AppPaths.resolveMihomoBinaryURL() }
    ) {
        self.paths = paths
        self.binaryURLProvider = binaryURLProvider
    }

    public func setHandlers(onOutput: OutputHandler?, onUnexpectedExit: ExitHandler?) {
        self.onOutput = onOutput
        self.onUnexpectedExit = onUnexpectedExit
    }

    public var isRunning: Bool {
        process?.isRunning ?? false
    }

    public func start(runtimeConfigPath: URL? = nil) async throws -> MihomoVersion {
        if let existing = process, existing.isRunning {
            let client = MihomoClient(socketPath: paths.userSocketPath)
            return try await client.getVersion()
        }

        guard let binaryURL = binaryURLProvider(),
              FileManager.default.isExecutableFile(atPath: binaryURL.path) else {
            throw AurelixError.mihomoBinaryNotFound
        }

        try paths.ensureDirectoriesExist()
        cleanupOrphanProcessAndSocket()

        let configURL = runtimeConfigPath ?? paths.runtimeConfigFile
        if !FileManager.default.fileExists(atPath: configURL.path) {
            let fallback = MihomoConfigBuilder.minimalBootstrapConfig(
                options: MihomoRuntimeOptions(socketPath: paths.userSocketPath)
            )
            try fallback.write(to: configURL, atomically: true, encoding: .utf8)
        }

        let proc = Process()
        proc.executableURL = binaryURL
        proc.arguments = [
            "-d", paths.applicationSupportDirectory.path,
            "-f", configURL.path,
            "-ext-ctl-unix", paths.userSocketPath,
        ]

        let outputPipe = Pipe()
        proc.standardOutput = outputPipe
        proc.standardError = outputPipe

        let outputCallback = self.onOutput
        outputPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else { return }
            for line in text.components(separatedBy: .newlines) where !line.isEmpty {
                outputCallback?(line)
            }
        }

        isStoppingIntentionally = false
        proc.terminationHandler = { [weak self] terminated in
            outputPipe.fileHandleForReading.readabilityHandler = nil
            let status = terminated.terminationStatus
            Task { [weak self] in
                await self?.handleTermination(status: status)
            }
        }

        do {
            try proc.run()
        } catch {
            outputPipe.fileHandleForReading.readabilityHandler = nil
            throw AurelixError.kernelStartFailed(error.localizedDescription)
        }

        self.process = proc
        persistPID(proc.processIdentifier)

        do {
            return try await waitForReadiness(timeoutSeconds: 6.0)
        } catch {
            await stop()
            throw error
        }
    }

    public func stop() async {
        isStoppingIntentionally = true
        guard let proc = process else {
            removePIDAndSocket()
            return
        }

        if proc.isRunning {
            proc.terminate() // SIGTERM
            let deadline = Date().addingTimeInterval(2.0)
            while proc.isRunning && Date() < deadline {
                try? await Task.sleep(nanoseconds: 50_000_000)
            }
            if proc.isRunning {
                kill(proc.processIdentifier, SIGKILL)
            }
        }

        process = nil
        removePIDAndSocket()
    }

    /// Synchronous shutdown helper for `applicationWillTerminate` and POSIX signal handlers.
    public nonisolated static func terminateOrphanSynchronously(paths: AppPaths = .default) {
        if let pidString = try? String(contentsOf: paths.pidFile, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
           let pid = Int32(pidString),
           pid > 1,
           Self.isMihomoProcess(pid: pid) {
            kill(pid, SIGTERM)
            usleep(200_000)
            if kill(pid, 0) == 0 {
                kill(pid, SIGKILL)
            }
        }
        try? FileManager.default.removeItem(at: paths.pidFile)
        unlink(paths.userSocketPath)
    }

    // MARK: - Internals

    private func handleTermination(status: Int32) {
        let wasIntentional = isStoppingIntentionally
        process = nil
        removePIDAndSocket()

        if !wasIntentional {
            onUnexpectedExit?(status)
        }
    }

    private func waitForReadiness(timeoutSeconds: TimeInterval) async throws -> MihomoVersion {
        let client = MihomoClient(socketPath: paths.userSocketPath)
        let deadline = Date().addingTimeInterval(timeoutSeconds)

        while Date() < deadline {
            if let proc = process, !proc.isRunning {
                throw AurelixError.kernelStartFailed(
                    "Mihomo exited prematurely with status \(proc.terminationStatus)."
                )
            }

            if FileManager.default.fileExists(atPath: paths.userSocketPath) {
                if let version = try? await client.getVersion() {
                    return version
                }
            }
            try await Task.sleep(nanoseconds: 100_000_000)
        }

        throw AurelixError.kernelNotReady
    }

    private func cleanupOrphanProcessAndSocket() {
        Self.terminateOrphanSynchronously(paths: paths)
    }

    private func persistPID(_ pid: Int32) {
        try? "\(pid)".write(to: paths.pidFile, atomically: true, encoding: .utf8)
    }

    private func removePIDAndSocket() {
        try? FileManager.default.removeItem(at: paths.pidFile)
        unlink(paths.userSocketPath)
    }

    private nonisolated static func isMihomoProcess(pid: Int32) -> Bool {
        var buffer = [UInt8](repeating: 0, count: 4096)
        let ret = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard ret > 0 else { return false }
        let path = String(decoding: buffer.prefix(Int(ret)), as: UTF8.self)
        return URL(fileURLWithPath: path).lastPathComponent.lowercased().contains("mihomo")
    }
}
