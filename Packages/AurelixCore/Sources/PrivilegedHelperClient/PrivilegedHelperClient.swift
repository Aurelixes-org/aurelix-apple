import AurelixShared
import Darwin
import Foundation

public enum PrivilegedHelperError: LocalizedError, Sendable, Equatable {
    case socketNotFound(String)
    case connectionFailed(String)
    case helperRejected(String)
    case protocolIncompatible(installedVersion: String?, expectedVersion: String)
    case decodingFailed(String)

    public var errorDescription: String? {
        switch self {
        case .socketNotFound(let path):
            return "Privileged Helper socket not found at \(path). Install and approve the TUN Helper in Settings."
        case .connectionFailed(let reason):
            return "Failed to communicate with Privileged Helper: \(reason)"
        case .helperRejected(let message):
            return "Privileged Helper rejected request: \(message)"
        case .protocolIncompatible(let installed, let expected):
            let current = installed ?? "legacy"
            return "Privileged Helper version (\(current)) is incompatible with this version of Aurelix (expected \(expected)). Please update the system network service."
        case .decodingFailed(let reason):
            return "Failed to decode Privileged Helper response: \(reason)"
        }
    }
}

/// Communicates with `link.aurelixes.macos.helper` over its Unix Domain Socket
/// using newline-delimited JSON messages.
public actor PrivilegedHelperClient {
    public let socketPath: String
    private let retryDelaysNanoseconds: [UInt64]
    private let queue = DispatchQueue(
        label: "link.aurelixes.macos.helper-client",
        qos: .userInitiated,
        attributes: .concurrent
    )
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public init(
        socketPath: String = AppPaths.default.helperSocketPath,
        retryDelaysNanoseconds: [UInt64] = AppDefaults.Timing.helperRetryDelaysNanoseconds
    ) {
        self.socketPath = socketPath
        self.retryDelaysNanoseconds = retryDelaysNanoseconds
    }

    public func ping(
        timeout: TimeInterval = AppDefaults.Timing.helperPingTimeoutSeconds,
        retryOnTransientFailure: Bool = true
    ) async throws -> HelperIPCResponse {
        try await send(
            HelperIPCRequest(command: .ping),
            timeout: timeout,
            retryOnTransientFailure: retryOnTransientFailure
        )
    }

    public func status(
        timeout: TimeInterval = AppDefaults.Timing.helperPingTimeoutSeconds,
        retryOnTransientFailure: Bool = true
    ) async throws -> HelperIPCResponse {
        try await send(
            HelperIPCRequest(command: .status),
            timeout: timeout,
            retryOnTransientFailure: retryOnTransientFailure
        )
    }

    /// Probes the running Helper daemon and verifies its IPC protocol version and daemon version
    /// match this build of Aurelix.
    @discardableResult
    public func checkCompatibility(
        expectedProtocolVersion: Int = HelperConstants.protocolVersion,
        expectedHelperVersion: String = HelperConstants.helperVersion,
        timeout: TimeInterval = AppDefaults.Timing.helperPingTimeoutSeconds,
        retryOnTransientFailure: Bool = true
    ) async throws -> HelperIPCResponse {
        let response = try await ping(
            timeout: timeout,
            retryOnTransientFailure: retryOnTransientFailure
        )

        guard response.ok else {
            if Self.isProtocolIncompatibilityResponse(response) {
                throw PrivilegedHelperError.protocolIncompatible(
                    installedVersion: response.helperVersion,
                    expectedVersion: expectedHelperVersion
                )
            }
            throw PrivilegedHelperError.helperRejected(response.errorMessage ?? "Unknown error")
        }

        let remoteProtocolVersion = response.protocolVersion ?? 0
        guard remoteProtocolVersion >= expectedProtocolVersion,
              response.helperVersion == expectedHelperVersion else {
            throw PrivilegedHelperError.protocolIncompatible(
                installedVersion: response.helperVersion,
                expectedVersion: expectedHelperVersion
            )
        }

        return response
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
        let response = try await send(
            request,
            timeout: AppDefaults.Timing.helperStartMihomoTimeoutSeconds,
            retryOnTransientFailure: true
        )
        guard response.ok else {
            if Self.isProtocolIncompatibilityResponse(response) {
                throw PrivilegedHelperError.protocolIncompatible(
                    installedVersion: response.helperVersion,
                    expectedVersion: HelperConstants.helperVersion
                )
            }
            throw PrivilegedHelperError.helperRejected(response.errorMessage ?? "Unknown error")
        }
        return response
    }

    public func stopMihomo() async throws -> HelperIPCResponse {
        let response = try await send(
            HelperIPCRequest(command: .stopMihomo),
            timeout: AppDefaults.Timing.helperStopMihomoTimeoutSeconds,
            retryOnTransientFailure: true
        )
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

        var noSigPipe: Int32 = 1
        _ = Darwin.setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))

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

    public func send(
        _ request: HelperIPCRequest,
        timeout: TimeInterval = AppDefaults.Timing.helperStartMihomoTimeoutSeconds,
        retryOnTransientFailure: Bool = true
    ) async throws -> HelperIPCResponse {
        var payload = try encoder.encode(request)
        payload.append(0x0A) // newline delimiter

        let maxRetries = retryOnTransientFailure ? retryDelaysNanoseconds.count : 0
        var attempt = 0

        while true {
            if !FileManager.default.fileExists(atPath: socketPath) {
                if attempt < maxRetries {
                    let delay = retryDelaysNanoseconds[attempt]
                    attempt += 1
                    try await Task.sleep(nanoseconds: delay)
                    continue
                }
                throw PrivilegedHelperError.socketNotFound(socketPath)
            }

            do {
                let responseData = try await sendRaw(payload: payload, timeout: timeout)
                do {
                    return try decoder.decode(HelperIPCResponse.self, from: responseData)
                } catch {
                    throw PrivilegedHelperError.decodingFailed(error.localizedDescription)
                }
            } catch let transportError as HelperTransportFailure {
                switch transportError {
                case .transientBeforeSend(let reason):
                    if attempt < maxRetries {
                        let delay = retryDelaysNanoseconds[attempt]
                        attempt += 1
                        try await Task.sleep(nanoseconds: delay)
                        continue
                    }
                    throw PrivilegedHelperError.connectionFailed(reason)
                case .permanent(let helperError):
                    throw helperError
                }
            }
        }
    }

    private func sendRaw(payload: Data, timeout: TimeInterval) async throws -> Data {
        let socketPath = self.socketPath
        let queue = self.queue

        return try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do {
                    let responseData = try Self.performPOSIXUDSExchange(
                        socketPath: socketPath,
                        payload: payload,
                        timeout: timeout
                    )
                    continuation.resume(returning: responseData)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// Performs a single newline-delimited request/response over a local `AF_UNIX` stream socket.
    /// Uses direct POSIX sockets rather than `NWConnection(..., using: .tcp)` so local IPC never
    /// fails with `ENETDOWN` ("Network is down") when macOS has no active network route (e.g.
    /// right after reboot before Wi-Fi associates or on headless CI runners).
    private nonisolated static func performPOSIXUDSExchange(
        socketPath: String,
        payload: Data,
        timeout: TimeInterval
    ) throws -> Data {
        let pathBytes = Array(socketPath.utf8CString)
        let maxLen = MemoryLayout.size(ofValue: sockaddr_un().sun_path)
        guard pathBytes.count <= maxLen else {
            throw HelperTransportFailure.permanent(
                .connectionFailed("Unix socket path exceeds macOS 104-byte limit: \(socketPath)")
            )
        }

        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else {
            let err = errno
            throw HelperTransportFailure.permanent(
                .connectionFailed("socket() failed: \(String(cString: strerror(err)))")
            )
        }
        defer { Darwin.close(fd) }

        var noSigPipe: Int32 = 1
        _ = Darwin.setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))

        let clampedTimeout = max(0.1, timeout)
        let wholeSeconds = Int(clampedTimeout)
        let microseconds = __darwin_suseconds_t((clampedTimeout - Double(wholeSeconds)) * 1_000_000)
        var tv = timeval(tv_sec: wholeSeconds, tv_usec: microseconds)
        _ = withUnsafePointer(to: &tv) { ptr in
            Darwin.setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, ptr, socklen_t(MemoryLayout<timeval>.size))
        }
        _ = withUnsafePointer(to: &tv) { ptr in
            Darwin.setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, ptr, socklen_t(MemoryLayout<timeval>.size))
        }

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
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
        guard connectResult == 0 else {
            let err = errno
            let message = "connect(\(socketPath)) failed: \(String(cString: strerror(err)))"
            if Self.isTransientConnectErrno(err) {
                throw HelperTransportFailure.transientBeforeSend(message)
            }
            throw HelperTransportFailure.permanent(.connectionFailed(message))
        }

        try payload.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return }
            var totalSent = 0
            while totalSent < payload.count {
                let n = Darwin.write(fd, base.advanced(by: totalSent), payload.count - totalSent)
                if n < 0 {
                    let err = errno
                    if err == EINTR { continue }
                    let message = "write() failed: \(String(cString: strerror(err)))"
                    if totalSent == 0 && (err == EPIPE || err == ECONNRESET) {
                        throw HelperTransportFailure.transientBeforeSend(message)
                    }
                    throw HelperTransportFailure.permanent(.connectionFailed(message))
                }
                if n == 0 {
                    throw HelperTransportFailure.permanent(.connectionFailed("write() returned 0 bytes."))
                }
                totalSent += n
            }
        }

        let deadline = Date().addingTimeInterval(clampedTimeout)
        var buffer = Data()
        var chunk = [UInt8](repeating: 0, count: 4096)
        while buffer.count < 65536 {
            let remaining = deadline.timeIntervalSinceNow
            if remaining <= 0 {
                throw HelperTransportFailure.permanent(.connectionFailed("Timed out waiting for Helper response."))
            }

            let n = Darwin.read(fd, &chunk, chunk.count)
            if n > 0 {
                buffer.append(contentsOf: chunk[0..<n])
                if let newlineIndex = buffer.firstIndex(of: 0x0A) {
                    return Data(buffer.prefix(upTo: newlineIndex))
                }
            } else if n == 0 {
                if !buffer.isEmpty {
                    return buffer
                }
                throw HelperTransportFailure.permanent(
                    .connectionFailed("Helper closed connection without a response.")
                )
            } else {
                let err = errno
                if err == EINTR { continue }
                if err == EAGAIN || err == EWOULDBLOCK {
                    throw HelperTransportFailure.permanent(
                        .connectionFailed("Timed out waiting for Helper response.")
                    )
                }
                throw HelperTransportFailure.permanent(
                    .connectionFailed("read() failed: \(String(cString: strerror(err)))")
                )
            }
        }

        return buffer
    }

    private nonisolated static func isTransientConnectErrno(_ err: Int32) -> Bool {
        switch err {
        case ENOENT, ECONNREFUSED, EACCES, EAGAIN, EWOULDBLOCK, EINTR, ETIMEDOUT:
            return true
        default:
            return false
        }
    }

    private nonisolated static func isProtocolIncompatibilityResponse(_ response: HelperIPCResponse) -> Bool {
        if response.errorCode == .incompatibleProtocol {
            return true
        }
        guard let message = response.errorMessage else { return false }
        return message.localizedCaseInsensitiveContains("Invalid IPC JSON")
            || message.localizedCaseInsensitiveContains("Invalid Mihomo helper binary path")
    }
}

private enum HelperTransportFailure: Error {
    case transientBeforeSend(String)
    case permanent(PrivilegedHelperError)
}
