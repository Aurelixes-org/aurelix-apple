import AurelixShared
import CryptoKit
import Darwin
import Foundation
@testable import MihomoCore
import XCTest

final class MihomoCoreTests: XCTestCase {
    func testHTTPParserContentLength() throws {
        let rawString = [
            "HTTP/1.1 200 OK",
            "Content-Type: application/json",
            "Content-Length: 22",
            "",
            "{\"version\":\"v1.19.35\"}",
        ].joined(separator: "\r\n")
        let raw = Data(rawString.utf8)
        let response = try UDSHTTPParser.parse(raw)
        XCTAssertEqual(response.statusCode, 200)
        XCTAssertEqual(response.headers["content-type"], "application/json")
        let decoded = try JSONDecoder().decode(MihomoVersion.self, from: response.body)
        XCTAssertEqual(decoded.version, "v1.19.35")
    }

    func testHTTPParserChunkedBody() throws {
        let rawString = [
            "HTTP/1.1 200 OK",
            "Transfer-Encoding: chunked",
            "",
            "B",
            "{\"version\":",
            "B",
            "\"v1.19.35\"}",
            "0",
            "",
            "",
        ].joined(separator: "\r\n")
        let raw = Data(rawString.utf8)
        let response = try UDSHTTPParser.parse(raw)
        XCTAssertEqual(response.statusCode, 200)
        let decoded = try JSONDecoder().decode(MihomoVersion.self, from: response.body)
        XCTAssertEqual(decoded.version, "v1.19.35")
    }

    func testConfigBuilderRejectsHTMLAndEmpty() {
        XCTAssertThrowsError(try MihomoConfigBuilder.validateYAML(""))
        XCTAssertThrowsError(try MihomoConfigBuilder.validateYAML("<!DOCTYPE html><html>404</html>"))
        XCTAssertThrowsError(try MihomoConfigBuilder.validateYAML("foo: bar\nbaz: qux"))
    }

    func testConfigBuilderInjectsRuntimeHeaderAndPreservesProxies() throws {
        let input = """
        mixed-port: 9999
        external-controller: 127.0.0.1:9090
        secret: old-secret
        mode: global
        proxies:
          - name: HK-01
            type: ss
        proxy-groups:
          - name: PROXY
            type: select
            proxies:
              - HK-01
        rules:
          - MATCH,PROXY
        """
        let options = MihomoRuntimeOptions(
            mixedPort: 7890,
            allowLan: false,
            mode: .rule,
            logLevel: "info",
            socketPath: "/tmp/test-aurelix.sock"
        )
        let built = try MihomoConfigBuilder.buildRuntimeConfig(from: input, options: options)

        XCTAssertTrue(built.contains("mixed-port: 7890"))
        XCTAssertTrue(built.contains("mode: rule"))
        XCTAssertTrue(built.contains("external-controller: \"\""))
        XCTAssertTrue(built.contains("external-controller-unix: \"/tmp/test-aurelix.sock\""))
        XCTAssertFalse(built.contains("mixed-port: 9999"))
        XCTAssertFalse(built.contains("secret: old-secret"))
        XCTAssertTrue(built.contains("name: HK-01"))
        XCTAssertTrue(built.contains("MATCH,PROXY"))
    }

    func testMihomoClientRESTAndWebSocketOverRealUDS() async throws {
        let sockPath = "/tmp/aurelix-test-\(UUID().uuidString.prefix(8)).sock"
        unlink(sockPath)
        defer { unlink(sockPath) }

        let server = try LocalMockUDSServer(socketPath: sockPath)
        server.start()
        defer { server.stop() }

        let client = MihomoClient(socketPath: sockPath)
        let version = try await client.getVersion()
        XCTAssertEqual(version.version, "v1.19.35")

        var samples: [MihomoTrafficSample] = []
        for try await sample in client.streamTraffic() {
            samples.append(sample)
            if samples.count >= 1 { break }
        }
        XCTAssertEqual(samples.first, MihomoTrafficSample(up: 1234, down: 5678))
    }
}

private final class LocalMockUDSServer: @unchecked Sendable {
    private let fd: Int32
    private var running = true
    private let queue = DispatchQueue(label: "test.uds.server")

    init(socketPath: String) throws {
        fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw NSError(domain: "UDS", code: Int(errno))
        }
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = Array(socketPath.utf8CString)
        withUnsafeMutablePointer(to: &addr.sun_path) { ptr in
            ptr.withMemoryRebound(to: CChar.self, capacity: pathBytes.count) { dst in
                for (idx, ch) in pathBytes.enumerated() {
                    dst[idx] = ch
                }
            }
        }
        let bindResult = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                bind(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bindResult == 0, listen(fd, 8) == 0 else {
            close(fd)
            throw NSError(domain: "UDS", code: Int(errno))
        }
    }

    func start() {
        queue.async { [weak self] in
            guard let self else { return }
            while self.running {
                let clientFD = accept(self.fd, nil, nil)
                if clientFD < 0 { break }
                self.handle(clientFD: clientFD)
            }
        }
    }

    func stop() {
        running = false
        shutdown(fd, SHUT_RDWR)
        close(fd)
    }

    private func handle(clientFD: Int32) {
        defer { close(clientFD) }
        var buf = [UInt8](repeating: 0, count: 4096)
        let n = read(clientFD, &buf, buf.count)
        guard n > 0, let req = String(bytes: buf[0..<n], encoding: .utf8) else { return }

        if req.hasPrefix("GET /version ") {
            let body = "{\"version\":\"v1.19.35\",\"meta\":true}"
            let resp = "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
            let bytes = Array(resp.utf8)
            _ = write(clientFD, bytes, bytes.count)
        } else if req.hasPrefix("GET /traffic ") {
            let keyLine = req.components(separatedBy: "\r\n").first { $0.lowercased().hasPrefix("sec-websocket-key:") }
            let key = keyLine?.split(separator: ":").dropFirst().joined(separator: ":").trimmingCharacters(in: .whitespaces) ?? ""
            let acceptInput = key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
            let acceptKey = Data(Insecure.SHA1.hash(data: Data(acceptInput.utf8))).base64EncodedString()
            let upgrade = "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: \(acceptKey)\r\n\r\n"
            let upBytes = Array(upgrade.utf8)
            _ = write(clientFD, upBytes, upBytes.count)

            let payload = Array("{\"up\":1234,\"down\":5678}".utf8)
            var frame: [UInt8] = [0x81, UInt8(payload.count)]
            frame.append(contentsOf: payload)
            _ = write(clientFD, frame, frame.count)

            let closeFrame: [UInt8] = [0x88, 0x00]
            _ = write(clientFD, closeFrame, closeFrame.count)
        }
    }
}
