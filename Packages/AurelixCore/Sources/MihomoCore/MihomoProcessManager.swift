import AurelixShared
import Darwin
import Foundation

private final class RecentOutputBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private let maxLines: Int
    private var lines: [String] = []

    init(maxLines: Int = 20) {
        self.maxLines = maxLines
    }

    func append(_ line: String) {
        lock.lock()
        lines.append(line)
        if lines.count > maxLines {
            lines.removeFirst(lines.count - maxLines)
        }
        lock.unlock()
    }

    func summary(tail count: Int = 5) -> String {
        lock.lock()
        let tail = lines.suffix(count)
        lock.unlock()
        return tail.joined(separator: " | ")
    }
}

public actor MihomoProcessManager {
    public typealias ExitHandler = @Sendable (Int32) -> Void
    public typealias OutputHandler = @Sendable (String) -> Void

    private let paths: AppPaths
    private let binaryURLProvider: @Sendable () -> URL?
    private let geoDataSourceDirectory: URL?
    private var process: Process?
    private var isStoppingIntentionally = false
    private var onUnexpectedExit: ExitHandler?
    private var onOutput: OutputHandler?

    public init(
        paths: AppPaths = .default,
        binaryURLProvider: @escaping @Sendable () -> URL? = { AppPaths.resolveMihomoBinaryURL() },
        geoDataSourceDirectory: URL? = nil
    ) {
        self.paths = paths
        self.binaryURLProvider = binaryURLProvider
        self.geoDataSourceDirectory = geoDataSourceDirectory
    }

    public func setHandlers(onOutput: OutputHandler?, onUnexpectedExit: ExitHandler?) {
        self.onOutput = onOutput
        self.onUnexpectedExit = onUnexpectedExit
    }

    public var isRunning: Bool {
        process?.isRunning ?? false
    }

    public func start(
        runtimeConfigPath: URL? = nil,
        readinessTimeout: TimeInterval = AppDefaults.Timing.kernelReadinessTimeoutSeconds
    ) async throws -> MihomoVersion {
        if let existing = process, existing.isRunning {
            let client = MihomoClient(socketPath: paths.userSocketPath)
            return try await client.getVersion()
        }

        guard let binaryURL = binaryURLProvider(),
              FileManager.default.isExecutableFile(atPath: binaryURL.path) else {
            throw AurelixError.mihomoBinaryNotFound
        }

        try paths.ensureDirectoriesExist()
        seedGeoDataIfNeeded(binaryURL: binaryURL)
        removeUnwritableCacheDBIfNeeded()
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
        let startupOutput = RecentOutputBuffer()
        outputPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            guard let text = String(data: data, encoding: .utf8) else { return }
            for line in text.components(separatedBy: .newlines) where !line.isEmpty {
                startupOutput.append(line)
                #if DEBUG
                fputs("[mihomo] \(line)\n", stderr)
                #endif
                outputCallback?(line)
            }
        }

        isStoppingIntentionally = false
        proc.terminationHandler = { [weak self] terminated in
            outputPipe.fileHandleForReading.readabilityHandler = nil
            let status = terminated.terminationStatus
            Task { [weak self] in
                await self?.handleTermination(process: terminated, status: status)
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
            return try await waitForReadiness(
                process: proc,
                startupOutput: startupOutput,
                timeoutSeconds: readinessTimeout
            )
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
            let deadline = Date().addingTimeInterval(AppDefaults.Timing.kernelGracefulStopTimeoutSeconds)
            while proc.isRunning && Date() < deadline {
                try? await Task.sleep(nanoseconds: AppDefaults.Timing.kernelExitPollIntervalNanoseconds)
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

    private func seedGeoDataIfNeeded(binaryURL: URL) {
        do {
            let report = try GeoDataSeeder.seedIfNeeded(
                into: paths.applicationSupportDirectory,
                bundledDirectory: geoDataSourceDirectory,
                derivedFromMihomoBinaryPath: binaryURL.path
            )
            if !report.seededFiles.isEmpty {
                let message = "Seeded bundled geodata into \(paths.applicationSupportDirectory.path): \(report.seededFiles.joined(separator: ", "))"
                #if DEBUG
                fputs("[mihomo] \(message)\n", stderr)
                #endif
                onOutput?(message)
            }
            if !report.missingBundledFiles.isEmpty {
                let message = "Bundled geodata not found for: \(report.missingBundledFiles.joined(separator: ", "))"
                #if DEBUG
                fputs("[mihomo] \(message)\n", stderr)
                #endif
                onOutput?(message)
            }
        } catch {
            let message = "Failed to seed bundled geodata: \(error.localizedDescription)"
            #if DEBUG
            fputs("[mihomo] \(message)\n", stderr)
            #endif
            onOutput?(message)
        }
    }

    private func handleTermination(process terminated: Process, status: Int32) {
        guard self.process === terminated else { return }
        let wasIntentional = isStoppingIntentionally
        self.process = nil
        removePIDAndSocket()

        if !wasIntentional {
            onUnexpectedExit?(status)
        }
    }

    private func waitForReadiness(
        process proc: Process,
        startupOutput: RecentOutputBuffer,
        timeoutSeconds: TimeInterval
    ) async throws -> MihomoVersion {
        let client = MihomoClient(socketPath: paths.userSocketPath)
        let deadline = Date().addingTimeInterval(timeoutSeconds)

        while Date() < deadline {
            if !proc.isRunning {
                // Allow a brief flush of any remaining pipe bytes before formatting the error.
                try? await Task.sleep(nanoseconds: AppDefaults.Timing.kernelExitPollIntervalNanoseconds)
                let outputSummary = startupOutput.summary()
                let suffix = outputSummary.isEmpty ? "" : " Output: \(outputSummary)"
                throw AurelixError.kernelStartFailed(
                    "Mihomo exited prematurely with status \(proc.terminationStatus).\(suffix)"
                )
            }

            if FileManager.default.fileExists(atPath: paths.userSocketPath) {
                if let version = try? await client.getVersion(
                    timeout: AppDefaults.Timing.kernelReadinessProbeTimeoutSeconds
                ) {
                    return version
                }
            }
            try await Task.sleep(nanoseconds: AppDefaults.Timing.kernelPollIntervalNanoseconds)
        }

        if !proc.isRunning {
            let outputSummary = startupOutput.summary()
            let suffix = outputSummary.isEmpty ? "" : " Output: \(outputSummary)"
            throw AurelixError.kernelStartFailed(
                "Mihomo exited prematurely with status \(proc.terminationStatus).\(suffix)"
            )
        }

        let outputSummary = startupOutput.summary()
        if !outputSummary.isEmpty {
            throw AurelixError.kernelStartFailed(
                "Mihomo control socket timed out after \(Int(timeoutSeconds))s. Last output: \(outputSummary)"
            )
        }
        throw AurelixError.kernelNotReady
    }

    private func removeUnwritableCacheDBIfNeeded() {
        let cacheDB = paths.applicationSupportDirectory.appendingPathComponent("cache.db", isDirectory: false)
        let fm = FileManager.default
        if fm.fileExists(atPath: cacheDB.path) && !fm.isWritableFile(atPath: cacheDB.path) {
            try? fm.removeItem(at: cacheDB)
        }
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
        let name = URL(fileURLWithPath: path).lastPathComponent.lowercased()
        return name.contains("aurelix-core") || name.contains("mihomo")
    }
}
