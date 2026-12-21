import AurelixShared
import Darwin
import Foundation

/// Root daemon hosting Mihomo with `utun` & routing privileges and exposing
/// a code-signature-verified Unix Domain Socket control endpoint.
final class HelperDaemonServer {
    private let socketPath: String
    private let verifier = PeerCodeSignatureVerifier()
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    private var serverFD: Int32 = -1
    private var runningProcess: Process?
    private var activeMihomoSocketPath: String?
    private var clientExitMonitor: DispatchSourceProcess?
    private let stateLock = NSLock()

    init(socketPath: String = AppPaths.default.helperSocketPath) {
        self.socketPath = socketPath
    }

    func run() throws -> Never {
        installSignalHandlers()

        unlink(socketPath)

        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        serverFD = fd

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = Array(socketPath.utf8)
        let maxLen = MemoryLayout.size(ofValue: addr.sun_path)
        guard pathBytes.count < maxLen else {
            close(fd)
            throw NSError(domain: "AurelixHelper", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Socket path exceeds sun_path limit: \(socketPath)",
            ])
        }

        withUnsafeMutableBytes(of: &addr.sun_path) { raw in
            raw.copyBytes(from: pathBytes)
            raw[pathBytes.count] = 0
        }

        let bindResult = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                bind(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bindResult == 0 else {
            let err = errno
            close(fd)
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(err))
        }

        // Allow non-root Aurelix app to connect; every connection is authenticated
        // via `SecCodeCheckValidity` before any command is accepted.
        chmod(socketPath, 0o666)

        guard listen(fd, 16) == 0 else {
            let err = errno
            close(fd)
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(err))
        }

        while true {
            let clientFD = accept(fd, nil, nil)
            if clientFD < 0 {
                if errno == EINTR { continue }
                usleep(50_000)
                continue
            }

            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                self?.handleClient(fd: clientFD)
            }
        }
    }

    private func handleClient(fd: Int32) {
        defer { close(fd) }

        let peerPID: pid_t
        switch verifier.verifyPeer(fileDescriptor: fd) {
        case .failure(let error):
            sendResponse(HelperIPCResponse(ok: false, errorMessage: error.localizedDescription), to: fd)
            return
        case .success(let pid):
            peerPID = pid
        }

        guard let requestData = readLine(from: fd, maxBytes: 65536) else {
            sendResponse(HelperIPCResponse(ok: false, errorMessage: "Empty request."), to: fd)
            return
        }

        let request: HelperIPCRequest
        do {
            request = try decoder.decode(HelperIPCRequest.self, from: requestData)
        } catch {
            sendResponse(HelperIPCResponse(ok: false, errorMessage: "Invalid IPC JSON: \(error.localizedDescription)"), to: fd)
            return
        }

        let response = dispatch(request, clientPID: peerPID)
        sendResponse(response, to: fd)
    }

    private func dispatch(_ request: HelperIPCRequest, clientPID: pid_t) -> HelperIPCResponse {
        switch request.command {
        case .ping, .status:
            return currentStatusResponse(ok: true)

        case .startMihomo:
            guard let binaryPath = request.binaryPath,
                  let configPath = request.configPath,
                  let workingDirectory = request.workingDirectory else {
                return HelperIPCResponse(ok: false, errorMessage: "Missing required paths for startMihomo.")
            }
            let targetSocket = request.mihomoSocketPath ?? AppPaths.default.privilegedSocketPath
            return startMihomo(
                binaryPath: binaryPath,
                configPath: configPath,
                workingDirectory: workingDirectory,
                mihomoSocketPath: targetSocket,
                clientPID: clientPID
            )

        case .stopMihomo:
            stopMihomoInternal()
            return currentStatusResponse(ok: true)
        }
    }

    private func startMihomo(
        binaryPath: String,
        configPath: String,
        workingDirectory: String,
        mihomoSocketPath: String,
        clientPID: pid_t
    ) -> HelperIPCResponse {
        // Strict path validation to prevent arbitrary binary execution by root.
        let standardizedBinary = URL(fileURLWithPath: binaryPath).standardizedFileURL.path
        let standardizedConfig = URL(fileURLWithPath: configPath).standardizedFileURL.path
        let standardizedWorkDir = URL(fileURLWithPath: workingDirectory).standardizedFileURL.path

        guard (standardizedBinary.hasSuffix("/Contents/Helpers/aurelix-core")
                || standardizedBinary.hasSuffix("/Contents/Helpers/mihomo")),
              FileManager.default.isExecutableFile(atPath: standardizedBinary) else {
            return HelperIPCResponse(ok: false, errorMessage: "Invalid Mihomo helper binary path.")
        }

        guard standardizedConfig.hasSuffix(".yaml"),
              FileManager.default.fileExists(atPath: standardizedConfig) else {
            return HelperIPCResponse(ok: false, errorMessage: "Invalid Mihomo runtime config path.")
        }

        guard mihomoSocketPath.hasPrefix("/var/run/aurelix-") || mihomoSocketPath.hasPrefix("/tmp/aurelix-") else {
            return HelperIPCResponse(ok: false, errorMessage: "Invalid Mihomo UDS path.")
        }

        stopMihomoInternal()
        unlink(mihomoSocketPath)

        // Ensure bundled GeoSite.dat & GeoIP.dat exist in the target `-d` directory
        // (covers custom data directories or first-run TUN startup).
        _ = try? GeoDataSeeder.seedIfNeeded(
            into: URL(fileURLWithPath: standardizedWorkDir, isDirectory: true),
            derivedFromMihomoBinaryPath: standardizedBinary
        )

        let process = Process()
        process.executableURL = URL(fileURLWithPath: standardizedBinary)
        process.arguments = ["-d", standardizedWorkDir, "-f", standardizedConfig]

        let outputPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = outputPipe

        final class HelperOutputBuffer: @unchecked Sendable {
            private let lock = NSLock()
            private var lines: [String] = []

            func append(_ line: String) {
                lock.lock()
                lines.append(line)
                if lines.count > 10 {
                    lines.removeFirst(lines.count - 10)
                }
                lock.unlock()
            }

            func summary() -> String {
                lock.lock()
                let tail = lines.suffix(5).joined(separator: " | ")
                lock.unlock()
                return tail
            }
        }

        let outputBuffer = HelperOutputBuffer()
        outputPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            guard let text = String(data: data, encoding: .utf8) else { return }
            for line in text.components(separatedBy: .newlines) where !line.isEmpty {
                #if DEBUG
                fputs("[mihomo-helper] \(line)\n", stderr)
                #endif
                outputBuffer.append(line)
            }
        }

        process.terminationHandler = { _ in
            outputPipe.fileHandleForReading.readabilityHandler = nil
        }

        do {
            try process.run()
        } catch {
            outputPipe.fileHandleForReading.readabilityHandler = nil
            return HelperIPCResponse(ok: false, errorMessage: "Failed to launch Mihomo: \(error.localizedDescription)")
        }

        stateLock.lock()
        runningProcess = process
        activeMihomoSocketPath = mihomoSocketPath
        stateLock.unlock()

        // Wait up to 5s for Mihomo to bind its UDS, then grant user-app access.
        let deadline = Date().addingTimeInterval(5.0)
        var socketReady = false
        while Date() < deadline {
            if !process.isRunning {
                usleep(50_000)
                let tail = outputBuffer.summary()
                let suffix = tail.isEmpty ? "" : " Output: \(tail)"
                stopMihomoInternal()
                return HelperIPCResponse(
                    ok: false,
                    errorMessage: "Mihomo exited prematurely (code \(process.terminationStatus)).\(suffix)"
                )
            }
            if FileManager.default.fileExists(atPath: mihomoSocketPath) {
                chmod(mihomoSocketPath, 0o666)
                socketReady = true
                break
            }
            usleep(100_000)
        }

        guard socketReady else {
            let tail = outputBuffer.summary()
            let suffix = tail.isEmpty ? "" : " Last output: \(tail)"
            stopMihomoInternal()
            return HelperIPCResponse(
                ok: false,
                errorMessage: "Mihomo control socket did not become ready within 5s.\(suffix)"
            )
        }

        installClientExitMonitor(for: clientPID)
        return currentStatusResponse(ok: true)
    }

    /// Watches the calling Aurelix app PID via kernel EVFILT_PROC (NOTE_EXIT) so if the
    /// main app crashes or is SIGKILL'd while TUN is active, the root Mihomo process is
    /// automatically terminated and `utun` / routes are released.
    private func installClientExitMonitor(for clientPID: pid_t) {
        guard clientPID > 1 else { return }

        let source = DispatchSource.makeProcessSource(
            identifier: clientPID,
            eventMask: .exit,
            queue: .global(qos: .utility)
        )
        source.setEventHandler { [weak self] in
            self?.stopMihomoInternal()
        }

        stateLock.lock()
        let previous = clientExitMonitor
        clientExitMonitor = source
        stateLock.unlock()

        previous?.cancel()
        source.resume()

        // Guard against race where client exited before the monitor was resumed.
        if kill(clientPID, 0) == -1 && errno == ESRCH {
            stopMihomoInternal()
        }
    }

    private func stopMihomoInternal() {
        stateLock.lock()
        let proc = runningProcess
        let sock = activeMihomoSocketPath
        let monitor = clientExitMonitor
        runningProcess = nil
        activeMihomoSocketPath = nil
        clientExitMonitor = nil
        stateLock.unlock()

        monitor?.cancel()

        if let proc, proc.isRunning {
            proc.terminate()
            let deadline = Date().addingTimeInterval(3.0)
            while proc.isRunning && Date() < deadline {
                usleep(50_000)
            }
            if proc.isRunning {
                kill(proc.processIdentifier, SIGKILL)
            }
        }

        if let sock {
            unlink(sock)
        }
    }

    private func currentStatusResponse(ok: Bool, errorMessage: String? = nil) -> HelperIPCResponse {
        stateLock.lock()
        let isRunning = runningProcess?.isRunning ?? false
        let pid = isRunning ? runningProcess?.processIdentifier : nil
        let sock = isRunning ? activeMihomoSocketPath : nil
        stateLock.unlock()

        return HelperIPCResponse(
            ok: ok,
            helperVersion: HelperConstants.helperVersion,
            mihomoRunning: isRunning,
            mihomoPid: pid,
            mihomoSocketPath: sock,
            errorMessage: errorMessage
        )
    }

    private func readLine(from fd: Int32, maxBytes: Int) -> Data? {
        var buffer = Data()
        var chunk = [UInt8](repeating: 0, count: 4096)
        while buffer.count < maxBytes {
            let n = read(fd, &chunk, chunk.count)
            if n <= 0 { break }
            buffer.append(contentsOf: chunk[0..<n])
            if let newlineIdx = buffer.firstIndex(of: 0x0A) {
                return Data(buffer.prefix(upTo: newlineIdx))
            }
        }
        return buffer.isEmpty ? nil : buffer
    }

    private func sendResponse(_ response: HelperIPCResponse, to fd: Int32) {
        guard var data = try? encoder.encode(response) else { return }
        data.append(0x0A)
        data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            var totalSent = 0
            while totalSent < data.count {
                let sent = write(fd, base.advanced(by: totalSent), data.count - totalSent)
                if sent <= 0 { break }
                totalSent += sent
            }
        }
    }

    private func installSignalHandlers() {
        for sig in [SIGTERM, SIGINT] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .global(qos: .userInitiated))
            source.setEventHandler { [weak self] in
                self?.stopMihomoInternal()
                if let path = self?.socketPath {
                    unlink(path)
                }
                exit(0)
            }
            source.resume()
        }
    }
}
