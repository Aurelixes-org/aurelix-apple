import AurelixShared
import Darwin
import Foundation

// MARK: - HTTP/1.1 Response & Parser

public struct UDSHTTPResponse: Sendable, Equatable {
    public let statusCode: Int
    public let headers: [String: String]
    public let body: Data

    public init(statusCode: Int, headers: [String: String], body: Data) {
        self.statusCode = statusCode
        self.headers = headers
        self.body = body
    }
}

public enum UDSHTTPParser {
    private static let headerDelimiter = Data([0x0D, 0x0A, 0x0D, 0x0A]) // \r\n\r\n

    public static func parse(_ raw: Data) throws -> UDSHTTPResponse {
        guard let delimiterRange = raw.range(of: headerDelimiter) else {
            throw AurelixError.udsDecodingFailed("Incomplete HTTP response headers")
        }

        let headerData = raw.subdata(in: raw.startIndex..<delimiterRange.lowerBound)
        let bodyRaw = raw.subdata(in: delimiterRange.upperBound..<raw.endIndex)

        guard let headerString = String(data: headerData, encoding: .utf8) else {
            throw AurelixError.udsDecodingFailed("HTTP headers are not valid UTF-8")
        }

        let lines = headerString.components(separatedBy: "\r\n")
        guard let statusLine = lines.first else {
            throw AurelixError.udsDecodingFailed("Missing HTTP status line")
        }

        let statusParts = statusLine.split(separator: " ", maxSplits: 2)
        guard statusParts.count >= 2, let statusCode = Int(statusParts[1]) else {
            throw AurelixError.udsDecodingFailed("Malformed HTTP status line: \(statusLine)")
        }

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colonIndex = line.firstIndex(of: ":") else { continue }
            let key = line[..<colonIndex].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colonIndex)...].trimmingCharacters(in: .whitespaces)
            headers[key] = value
        }

        let body: Data
        if let transferEncoding = headers["transfer-encoding"],
           transferEncoding.lowercased().contains("chunked") {
            body = try decodeChunkedBody(bodyRaw)
        } else if let contentLengthStr = headers["content-length"],
                  let contentLength = Int(contentLengthStr) {
            body = bodyRaw.prefix(contentLength)
        } else {
            body = bodyRaw
        }

        return UDSHTTPResponse(statusCode: statusCode, headers: headers, body: body)
    }

    public static func decodeChunkedBody(_ data: Data) throws -> Data {
        var result = Data()
        var cursor = data.startIndex
        let crlf = Data([0x0D, 0x0A])

        while cursor < data.endIndex {
            guard let lineEnd = data.range(of: crlf, in: cursor..<data.endIndex) else {
                break
            }
            let sizeData = data.subdata(in: cursor..<lineEnd.lowerBound)
            guard let sizeLine = String(data: sizeData, encoding: .ascii) else {
                throw AurelixError.udsDecodingFailed("Invalid chunk size encoding")
            }
            let hexPart = sizeLine.split(separator: ";").first.map(String.init) ?? sizeLine
            guard let chunkSize = Int(hexPart.trimmingCharacters(in: .whitespaces), radix: 16) else {
                throw AurelixError.udsDecodingFailed("Invalid chunk size hex: \(sizeLine)")
            }

            cursor = lineEnd.upperBound
            if chunkSize == 0 {
                break
            }

            guard cursor + chunkSize <= data.endIndex else {
                throw AurelixError.udsDecodingFailed("Truncated chunked HTTP body")
            }
            result.append(data.subdata(in: cursor..<(cursor + chunkSize)))
            cursor += chunkSize

            // Skip trailing \r\n after chunk payload
            if cursor + 2 <= data.endIndex {
                cursor += 2
            }
        }

        return result
    }
}

// MARK: - Low-level AF_UNIX Socket Helpers

private enum UDSSocketHelper {
    static func connectUnixSocket(path: String, timeoutSeconds: TimeInterval) throws -> Int32 {
        let pathBytes = Array(path.utf8CString)
        guard pathBytes.count <= MemoryLayout.size(ofValue: sockaddr_un().sun_path) else {
            throw AurelixError.udsConnectionFailed("Unix socket path exceeds macOS 104-byte limit: \(path)")
        }

        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw AurelixError.udsConnectionFailed("socket() failed: \(String(cString: strerror(errno)))")
        }

        // Prevent SIGPIPE on broken local socket writes
        var noSigPipe: Int32 = 1
        _ = setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))

        // Configure read/write timeouts
        var tv = timeval(
            tv_sec: Int(max(1, timeoutSeconds)),
            tv_usec: __darwin_suseconds_t((timeoutSeconds.truncatingRemainder(dividingBy: 1)) * 1_000_000)
        )
        _ = setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        _ = setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutablePointer(to: &addr.sun_path) { ptr in
            ptr.withMemoryRebound(to: CChar.self, capacity: pathBytes.count) { dst in
                for (idx, ch) in pathBytes.enumerated() {
                    dst[idx] = ch
                }
            }
        }

        let connectResult = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.connect(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }

        guard connectResult == 0 else {
            let err = String(cString: strerror(errno))
            Darwin.close(fd)
            throw AurelixError.udsConnectionFailed("connect(\(path)) failed: \(err)")
        }

        return fd
    }

    static func writeAll(fd: Int32, data: Data) throws {
        try data.withUnsafeBytes { rawBuffer in
            guard let base = rawBuffer.baseAddress else { return }
            var totalWritten = 0
            while totalWritten < rawBuffer.count {
                let written = Darwin.write(fd, base.advanced(by: totalWritten), rawBuffer.count - totalWritten)
                if written < 0 {
                    if errno == EINTR { continue }
                    throw AurelixError.udsConnectionFailed("write() failed: \(String(cString: strerror(errno)))")
                }
                if written == 0 {
                    throw AurelixError.udsConnectionFailed("write() returned 0 bytes")
                }
                totalWritten += written
            }
        }
    }
}

// MARK: - UDS HTTP/1.1 Client

final class UDSHTTPTransport: Sendable {
    let socketPath: String
    private let queue = DispatchQueue(label: "link.aurelixes.macos.uds-http", qos: .userInitiated, attributes: .concurrent)

    init(socketPath: String) {
        self.socketPath = socketPath
    }

    func send(
        method: String,
        path: String,
        body: Data? = nil,
        contentType: String? = nil,
        timeout: TimeInterval = 15
    ) async throws -> UDSHTTPResponse {
        let socketPath = self.socketPath

        var requestLines = [
            "\(method) \(path) HTTP/1.1",
            "Host: localhost",
            "User-Agent: Aurelix-macOS/1.0",
            "Accept: application/json",
            "Connection: close",
        ]
        if let body {
            requestLines.append("Content-Length: \(body.count)")
            if let contentType {
                requestLines.append("Content-Type: \(contentType)")
            }
        }
        var requestData = Data((requestLines.joined(separator: "\r\n") + "\r\n\r\n").utf8)
        if let body {
            requestData.append(body)
        }

        let rawResponse: Data = try await withCheckedThrowingContinuation { continuation in
            queue.async { [requestData] in
                do {
                    let fd = try UDSSocketHelper.connectUnixSocket(path: socketPath, timeoutSeconds: timeout)
                    defer { Darwin.close(fd) }

                    try UDSSocketHelper.writeAll(fd: fd, data: requestData)

                    var buffer = Data()
                    var chunk = [UInt8](repeating: 0, count: 16384)
                    while true {
                        let bytesRead = Darwin.read(fd, &chunk, chunk.count)
                        if bytesRead > 0 {
                            buffer.append(chunk, count: bytesRead)
                        } else if bytesRead == 0 {
                            break
                        } else {
                            if errno == EINTR { continue }
                            if !buffer.isEmpty { break }
                            throw AurelixError.udsConnectionFailed("read() failed: \(String(cString: strerror(errno)))")
                        }
                    }

                    continuation.resume(returning: buffer)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }

        return try UDSHTTPParser.parse(rawResponse)
    }
}

// MARK: - RFC 6455 WebSocket Client over UDS (supports exact paths like /traffic, /logs, /connections)

final class UDSWebSocketClient: Sendable {
    let socketPath: String
    private let queue = DispatchQueue(label: "link.aurelixes.macos.uds-ws", qos: .userInitiated, attributes: .concurrent)

    init(socketPath: String) {
        self.socketPath = socketPath
    }

    func streamTextMessages(path: String) -> AsyncThrowingStream<Data, Error> {
        let socketPath = self.socketPath
        let queue = self.queue

        return AsyncThrowingStream { continuation in
            let state = WSStreamState(continuation: continuation)

            continuation.onTermination = { _ in
                state.close()
            }

            queue.async {
                do {
                    let fd = try UDSSocketHelper.connectUnixSocket(path: socketPath, timeoutSeconds: 10)
                    state.attachFD(fd)

                    // Clear receive timeout for long-lived WebSocket stream (cancellation closes fd)
                    var noTimeout = timeval(tv_sec: 0, tv_usec: 0)
                    _ = setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &noTimeout, socklen_t(MemoryLayout<timeval>.size))

                    var keyBytes = [UInt8](repeating: 0, count: 16)
                    for idx in keyBytes.indices {
                        keyBytes[idx] = UInt8.random(in: 0...255)
                    }
                    let wsKey = Data(keyBytes).base64EncodedString()
                    let handshake = [
                        "GET \(path) HTTP/1.1",
                        "Host: localhost",
                        "Upgrade: websocket",
                        "Connection: Upgrade",
                        "Sec-WebSocket-Key: \(wsKey)",
                        "Sec-WebSocket-Version: 13",
                        "",
                        "",
                    ].joined(separator: "\r\n")

                    try UDSSocketHelper.writeAll(fd: fd, data: Data(handshake.utf8))

                    var chunk = [UInt8](repeating: 0, count: 16384)
                    while !state.isClosed {
                        let bytesRead = Darwin.read(fd, &chunk, chunk.count)
                        if bytesRead > 0 {
                            try state.consume(Data(bytes: chunk, count: bytesRead))
                        } else if bytesRead == 0 {
                            state.finish()
                            break
                        } else {
                            if errno == EINTR { continue }
                            if state.isClosed { break }
                            throw AurelixError.udsConnectionFailed("WebSocket read() failed: \(String(cString: strerror(errno)))")
                        }
                    }
                } catch {
                    if !state.isClosed {
                        state.fail(error)
                    }
                }
            }
        }
    }

    private final class WSStreamState: @unchecked Sendable {
        private let lock = NSLock()
        private var fd: Int32 = -1
        private var continuation: AsyncThrowingStream<Data, Error>.Continuation?
        private var closed = false
        private var handshakeCompleted = false
        private var buffer = Data()
        private var fragmentedPayload = Data()
        private let delimiter = Data([0x0D, 0x0A, 0x0D, 0x0A])

        init(continuation: AsyncThrowingStream<Data, Error>.Continuation) {
            self.continuation = continuation
        }

        func attachFD(_ descriptor: Int32) {
            lock.lock()
            if closed {
                lock.unlock()
                Darwin.close(descriptor)
                return
            }
            fd = descriptor
            lock.unlock()
        }

        var isClosed: Bool {
            lock.lock()
            defer { lock.unlock() }
            return closed
        }

        func consume(_ incoming: Data) throws {
            lock.lock()
            defer { lock.unlock() }
            guard !closed else { return }

            buffer.append(incoming)

            if !handshakeCompleted {
                guard let range = buffer.range(of: delimiter) else {
                    return
                }
                let headerData = buffer.subdata(in: buffer.startIndex..<range.lowerBound)
                guard let headerText = String(data: headerData, encoding: .utf8),
                      headerText.contains("101") else {
                    throw AurelixError.udsConnectionFailed("WebSocket upgrade rejected")
                }
                buffer.removeSubrange(buffer.startIndex..<range.upperBound)
                handshakeCompleted = true
            }

            try parseFramesLocked()
        }

        private func parseFramesLocked() throws {
            while buffer.count >= 2 {
                let b0 = buffer[buffer.startIndex]
                let b1 = buffer[buffer.index(buffer.startIndex, offsetBy: 1)]

                let fin = (b0 & 0x80) != 0
                let opcode = b0 & 0x0F
                let masked = (b1 & 0x80) != 0
                var payloadLength = UInt64(b1 & 0x7F)
                var headerLength = 2

                if payloadLength == 126 {
                    guard buffer.count >= 4 else { return }
                    let high = UInt64(buffer[buffer.index(buffer.startIndex, offsetBy: 2)])
                    let low = UInt64(buffer[buffer.index(buffer.startIndex, offsetBy: 3)])
                    payloadLength = (high << 8) | low
                    headerLength = 4
                } else if payloadLength == 127 {
                    guard buffer.count >= 10 else { return }
                    var len: UInt64 = 0
                    for i in 0..<8 {
                        len = (len << 8) | UInt64(buffer[buffer.index(buffer.startIndex, offsetBy: 2 + i)])
                    }
                    payloadLength = len
                    headerLength = 10
                }

                let maskLength = masked ? 4 : 0
                let totalFrameLength = headerLength + maskLength + Int(payloadLength)
                guard buffer.count >= totalFrameLength else {
                    return
                }

                let maskStart = buffer.index(buffer.startIndex, offsetBy: headerLength)
                let payloadStart = buffer.index(maskStart, offsetBy: maskLength)
                let payloadEnd = buffer.index(payloadStart, offsetBy: Int(payloadLength))
                var payload = buffer.subdata(in: payloadStart..<payloadEnd)

                if masked {
                    let maskBytes = Array(buffer.subdata(in: maskStart..<payloadStart))
                    var unmasked = [UInt8](payload)
                    for i in unmasked.indices {
                        unmasked[i] ^= maskBytes[i % 4]
                    }
                    payload = Data(unmasked)
                }

                buffer.removeSubrange(buffer.startIndex..<payloadEnd)

                switch opcode {
                case 0x01, 0x02:
                    if fin {
                        continuation?.yield(payload)
                    } else {
                        fragmentedPayload = payload
                    }
                case 0x00:
                    fragmentedPayload.append(payload)
                    if fin {
                        continuation?.yield(fragmentedPayload)
                        fragmentedPayload.removeAll(keepingCapacity: true)
                    }
                case 0x08:
                    closed = true
                    let cont = continuation
                    continuation = nil
                    let descriptor = fd
                    fd = -1
                    if descriptor >= 0 {
                        Darwin.shutdown(descriptor, SHUT_RDWR)
                        Darwin.close(descriptor)
                    }
                    cont?.finish()
                    return
                case 0x09:
                    sendPongLocked(payload: payload)
                default:
                    break
                }
            }
        }

        private func sendPongLocked(payload: Data) {
            guard fd >= 0, payload.count < 126 else { return }
            var frame = Data([0x8A, UInt8(0x80 | payload.count)])
            let mask: [UInt8] = (0..<4).map { _ in UInt8.random(in: 0...255) }
            frame.append(contentsOf: mask)
            let bytes = [UInt8](payload)
            for (i, b) in bytes.enumerated() {
                frame.append(b ^ mask[i % 4])
            }
            try? UDSSocketHelper.writeAll(fd: fd, data: frame)
        }

        func fail(_ error: Error) {
            lock.lock()
            guard !closed else {
                lock.unlock()
                return
            }
            closed = true
            let cont = continuation
            continuation = nil
            let descriptor = fd
            fd = -1
            lock.unlock()

            if descriptor >= 0 {
                Darwin.shutdown(descriptor, SHUT_RDWR)
                Darwin.close(descriptor)
            }
            cont?.finish(throwing: error)
        }

        func finish() {
            lock.lock()
            guard !closed else {
                lock.unlock()
                return
            }
            closed = true
            let cont = continuation
            continuation = nil
            let descriptor = fd
            fd = -1
            lock.unlock()

            if descriptor >= 0 {
                Darwin.shutdown(descriptor, SHUT_RDWR)
                Darwin.close(descriptor)
            }
            cont?.finish()
        }

        func close() {
            finish()
        }
    }
}
