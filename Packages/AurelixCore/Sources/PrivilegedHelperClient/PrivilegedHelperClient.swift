import AurelixShared
import Darwin
import Foundation
import Network

public enum PrivilegedHelperError: LocalizedError, Sendable {
    case socketNotFound(String)
    case connectionFailed(String)
    case helperRejected(String)
    case decodingFailed(String)

    public var errorDescription: String? {
        switch self {
        case .socketNotFound(let path):
            return "Privileged Helper socket not found at \(path). Install and approve the TUN Helper in Settings."
        case .connectionFailed(let reason):
            return "Failed to communicate with Privileged Helper: \(reason)"
        case .helperRejected(let message):
            return "Privileged Helper rejected request: \(message)"
        case .decodingFailed(let reason):
            return "Failed to decode Privileged Helper response: \(reason)"
        }
    }
}

/// Communicates with `link.aurelixes.macos.helper` over its Unix Domain Socket
/// using newline-delimited JSON messages.
public actor PrivilegedHelperClient {
    public let socketPath: String
    private let queue = DispatchQueue(label: "link.aurelixes.macos.helper-client")
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public init(socketPath: String = AppPaths.default.helperSocketPath) {
        self.socketPath = socketPath
    }

    public func ping() async throws -> HelperIPCResponse {
        try await send(HelperIPCRequest(command: .ping))
    }

    public func status() async throws -> HelperIPCResponse {
        try await send(HelperIPCRequest(command: .status))
    }

    public func startMihomo(
        binaryPath: String,
        configPath: String,
        workingDirectory: String,
        mihomoSocketPath: String = AppPaths.default.privilegedSocketPath
    ) async throws -> HelperIPCResponse {
        let request = HelperIPCRequest(
            command: .startMihomo,
            binaryPath: binaryPath,
            configPath: configPath,
            workingDirectory: workingDirectory,
            mihomoSocketPath: mihomoSocketPath
        )
        let response = try await send(request)
        guard response.ok else {
            throw PrivilegedHelperError.helperRejected(response.errorMessage ?? "Unknown error")
        }
        return response
    }

    public func stopMihomo() async throws -> HelperIPCResponse {
        let response = try await send(HelperIPCRequest(command: .stopMihomo))
        guard response.ok else {
            throw PrivilegedHelperError.helperRejected(response.errorMessage ?? "Unknown error")
        }
        return response
    }

    /// Best-effort synchronous stop for `applicationWillTerminate` / `SIGTERM` / `SIGINT`
    /// so a running privileged TUN Mihomo instance is cleanly shut down when the user quits via Command+Q.
    public nonisolated static func stopMihomoSynchronously(
        socketPath: String = AppPaths.default.helperSocketPath,
        timeoutSeconds: Int = 1
    ) {
        guard FileManager.default.fileExists(atPath: socketPath) else { return }
        guard var payload = try? JSONEncoder().encode(HelperIPCRequest(command: .stopMihomo)) else { return }
        payload.append(0x0A)

        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return }
        defer { Darwin.close(fd) }

        var tv = timeval(tv_sec: timeoutSeconds, tv_usec: 0)
        _ = withUnsafePointer(to: &tv) { ptr in
            Darwin.setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, ptr, socklen_t(MemoryLayout<timeval>.size))
        }
        _ = withUnsafePointer(to: &tv) { ptr in
            Darwin.setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, ptr, socklen_t(MemoryLayout<timeval>.size))
        }

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = Array(socketPath.utf8CString)
        let maxLen = MemoryLayout.size(ofValue: addr.sun_path)
        guard pathBytes.count <= maxLen else { return }
        withUnsafeMutableBytes(of: &addr.sun_path) { buf in
            for (idx, byte) in pathBytes.enumerated() {
                buf[idx] = UInt8(bitPattern: byte)
            }
        }

        let addrLen = socklen_t(MemoryLayout<sockaddr_un>.size)
        let connectResult = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
                Darwin.connect(fd, saPtr, addrLen)
            }
        }
        guard connectResult == 0 else { return }

        payload.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return }
            var totalSent = 0
            while totalSent < payload.count {
                let n = Darwin.write(fd, base.advanced(by: totalSent), payload.count - totalSent)
                if n <= 0 { break }
                totalSent += n
            }
        }

        // Wait briefly for the helper's newline-delimited acknowledgment so stop completes before exit.
        var readBuf = [UInt8](repeating: 0, count: 512)
        while true {
            let n = Darwin.read(fd, &readBuf, readBuf.count)
            if n <= 0 { break }
            if readBuf[0..<n].contains(0x0A) { break }
        }
    }

    // MARK: - UDS Transport

    public func send(_ request: HelperIPCRequest, timeout: TimeInterval = 15) async throws -> HelperIPCResponse {
        guard FileManager.default.fileExists(atPath: socketPath) else {
            throw PrivilegedHelperError.socketNotFound(socketPath)
        }

        var payload = try encoder.encode(request)
        payload.append(0x0A) // newline delimiter

        let responseData = try await sendRaw(payload: payload, timeout: timeout)
        do {
            return try decoder.decode(HelperIPCResponse.self, from: responseData)
        } catch {
            throw PrivilegedHelperError.decodingFailed(error.localizedDescription)
        }
    }

    private func sendRaw(payload: Data, timeout: TimeInterval) async throws -> Data {
        let endpoint = NWEndpoint.unix(path: socketPath)
        let connection = NWConnection(to: endpoint, using: NWParameters.tcp)

        return try await withCheckedThrowingContinuation { continuation in
            let session = HelperUDSRequestSession(
                connection: connection,
                queue: queue,
                payload: payload,
                timeout: timeout,
                continuation: continuation
            )
            session.start()
        }
    }
}

private final class HelperUDSRequestSession: @unchecked Sendable {
    private let lock = NSLock()
    private let connection: NWConnection
    private let queue: DispatchQueue
    private let payload: Data
    private let timeout: TimeInterval
    private var continuation: CheckedContinuation<Data, Error>?
    private var timer: DispatchSourceTimer?

    init(
        connection: NWConnection,
        queue: DispatchQueue,
        payload: Data,
        timeout: TimeInterval,
        continuation: CheckedContinuation<Data, Error>
    ) {
        self.connection = connection
        self.queue = queue
        self.payload = payload
        self.timeout = timeout
        self.continuation = continuation
    }

    func start() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + timeout)
        timer.setEventHandler {
            self.finish(.failure(PrivilegedHelperError.connectionFailed("Timed out waiting for Helper response.")))
        }
        self.timer = timer
        timer.resume()

        connection.stateUpdateHandler = { connState in
            switch connState {
            case .ready:
                self.connection.send(content: self.payload, completion: .contentProcessed { sendError in
                    if let sendError {
                        self.finish(.failure(PrivilegedHelperError.connectionFailed(sendError.localizedDescription)))
                        return
                    }
                    self.readLoop(buffer: Data())
                })
            case .failed(let error):
                self.finish(.failure(PrivilegedHelperError.connectionFailed(error.localizedDescription)))
            case .waiting(let error):
                self.finish(.failure(PrivilegedHelperError.connectionFailed(error.localizedDescription)))
            default:
                break
            }
        }

        connection.start(queue: queue)
    }

    private func readLoop(buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, isComplete, error in
            if let error {
                self.finish(.failure(PrivilegedHelperError.connectionFailed(error.localizedDescription)))
                return
            }

            var nextBuffer = buffer
            if let data, !data.isEmpty {
                nextBuffer.append(data)
            }

            if let newlineIndex = nextBuffer.firstIndex(of: 0x0A) {
                self.finish(.success(Data(nextBuffer.prefix(upTo: newlineIndex))))
                return
            }

            if isComplete {
                if !nextBuffer.isEmpty {
                    self.finish(.success(nextBuffer))
                } else {
                    self.finish(.failure(PrivilegedHelperError.connectionFailed("Helper closed connection without a response.")))
                }
                return
            }

            self.readLoop(buffer: nextBuffer)
        }
    }

    private func finish(_ result: Result<Data, Error>) {
        lock.lock()
        let cont = continuation
        continuation = nil
        let activeTimer = timer
        timer = nil
        lock.unlock()

        activeTimer?.cancel()
        connection.stateUpdateHandler = nil
        connection.cancel()
        cont?.resume(with: result)
    }
}
