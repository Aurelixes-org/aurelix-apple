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

    func testYAMLProxyParserBlockAndFlowStyles() {
        let yaml = """
        mixed-port: 7890
        mode: rule
        proxies:
          - name: "HK 01"
            type: vless
            server: hk1.example.com
            port: 443
          - { name: "JP 01", type: hysteria2, server: jp1.example.com, port: 443 }
        proxy-groups:
          - name: PROXY
            type: select
            proxies:
              - "HK 01"
              - "JP 01"
              - DIRECT
          - { name: Auto, type: url-test, proxies: ["HK 01", "JP 01"] }
        rules:
          - MATCH,PROXY
        """

        let parsed = MihomoYAMLProxyParser.parse(yaml: yaml)
        XCTAssertEqual(parsed.groups.count, 2)
        XCTAssertEqual(parsed.groups[0].name, "PROXY")
        XCTAssertEqual(parsed.groups[0].type, "Selector")
        XCTAssertEqual(parsed.groups[0].all, ["HK 01", "JP 01", "DIRECT"])
        XCTAssertEqual(parsed.groups[1].name, "Auto")
        XCTAssertEqual(parsed.groups[1].type, "URLTest")
        XCTAssertEqual(parsed.nodesByName["HK 01"]?.type, "vless")
        XCTAssertEqual(parsed.nodesByName["JP 01"]?.type, "hysteria2")
        XCTAssertEqual(parsed.endpointsByName["HK 01"]?.server, "hk1.example.com")
        XCTAssertEqual(parsed.endpointsByName["HK 01"]?.port, 443)
        XCTAssertEqual(parsed.endpointsByName["HK 01"]?.isQUICBased, false)
        XCTAssertEqual(parsed.endpointsByName["JP 01"]?.server, "jp1.example.com")
        XCTAssertEqual(parsed.endpointsByName["JP 01"]?.port, 443)
        XCTAssertEqual(parsed.endpointsByName["JP 01"]?.isQUICBased, true)
    }

    func testDirectNodeLatencyProberTCPAndUDP() async throws {
        // 1. Local TCP loopback listener
        let tcpFD = socket(AF_INET, SOCK_STREAM, 0)
        XCTAssertGreaterThanOrEqual(tcpFD, 0)
        defer { close(tcpFD) }
        var tcpAddr = sockaddr_in()
        tcpAddr.sin_family = sa_family_t(AF_INET)
        tcpAddr.sin_addr.s_addr = inet_addr("127.0.0.1")
        tcpAddr.sin_port = 0
        let bindRes = withUnsafePointer(to: &tcpAddr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(tcpFD, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        XCTAssertEqual(bindRes, 0)
        XCTAssertEqual(listen(tcpFD, 4), 0)
        var boundLen = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &tcpAddr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                getsockname(tcpFD, $0, &boundLen)
            }
        }
        let tcpPort = UInt16(bigEndian: tcpAddr.sin_port)

        let tcpRTT = await DirectNodeLatencyProber.probeTCP(host: "127.0.0.1", port: tcpPort, timeoutMs: 2000)
        XCTAssertGreaterThan(tcpRTT, 0)
        XCTAssertLessThan(tcpRTT, 500)

        // 2. Local UDP loopback responder (simulates QUIC Version Negotiation reply)
        let udpFD = socket(AF_INET, SOCK_DGRAM, 0)
        XCTAssertGreaterThanOrEqual(udpFD, 0)
        defer { close(udpFD) }
        var udpAddr = sockaddr_in()
        udpAddr.sin_family = sa_family_t(AF_INET)
        udpAddr.sin_addr.s_addr = inet_addr("127.0.0.1")
        udpAddr.sin_port = 0
        let udpBind = withUnsafePointer(to: &udpAddr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(udpFD, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        XCTAssertEqual(udpBind, 0)
        var udpLen = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &udpAddr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                getsockname(udpFD, $0, &udpLen)
            }
        }
        let udpPort = UInt16(bigEndian: udpAddr.sin_port)

        DispatchQueue.global().async {
            var buf = [UInt8](repeating: 0, count: 2048)
            var peer = sockaddr_in()
            var peerLen = socklen_t(MemoryLayout<sockaddr_in>.size)
            let n = withUnsafeMutablePointer(to: &peer) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    recvfrom(udpFD, &buf, buf.count, 0, $0, &peerLen)
                }
            }
            if n > 0 {
                let reply: [UInt8] = [0x80, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00]
                _ = withUnsafePointer(to: &peer) {
                    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        sendto(udpFD, reply, reply.count, 0, $0, peerLen)
                    }
                }
            }
        }

        let udpRTT = await DirectNodeLatencyProber.probeQUICUDP(host: "127.0.0.1", port: udpPort, timeoutMs: 2000)
        XCTAssertGreaterThan(udpRTT, 0)
        XCTAssertLessThan(udpRTT, 500)
    }

    func testGeoDataSeederCopiesMissingAndReplacesCorruptFiles() throws {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("aurelix-geo-test-\(UUID().uuidString)", isDirectory: true)
        let bundleDir = tempRoot.appendingPathComponent("bundle", isDirectory: true)
        let dataDir = tempRoot.appendingPathComponent("data", isDirectory: true)
        try fm.createDirectory(at: bundleDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempRoot) }

        let validGeoSite = Data(repeating: 0x5A, count: Int(GeoDataSeeder.minimumValidFileSize) + 128)
        let validGeoIP = Data(repeating: 0x3C, count: Int(GeoDataSeeder.minimumValidFileSize) + 256)
        try validGeoSite.write(to: bundleDir.appendingPathComponent("GeoSite.dat"))
        try validGeoIP.write(to: bundleDir.appendingPathComponent("GeoIP.dat"))

        // 1. Missing files -> both seeded.
        let report1 = try GeoDataSeeder.seedIfNeeded(into: dataDir, bundledDirectory: bundleDir)
        XCTAssertEqual(Set(report1.seededFiles), Set(["GeoSite.dat", "GeoIP.dat"]))
        XCTAssertTrue(report1.alreadyValidFiles.isEmpty)
        XCTAssertEqual(try Data(contentsOf: dataDir.appendingPathComponent("GeoSite.dat")), validGeoSite)
        XCTAssertEqual(try Data(contentsOf: dataDir.appendingPathComponent("GeoIP.dat")), validGeoIP)

        // 2. Both already valid -> skipped, existing content preserved.
        let customValidGeoIP = Data(repeating: 0x77, count: Int(GeoDataSeeder.minimumValidFileSize) + 512)
        try customValidGeoIP.write(to: dataDir.appendingPathComponent("GeoIP.dat"))
        let report2 = try GeoDataSeeder.seedIfNeeded(into: dataDir, bundledDirectory: bundleDir)
        XCTAssertTrue(report2.seededFiles.isEmpty)
        XCTAssertEqual(Set(report2.alreadyValidFiles), Set(["GeoSite.dat", "GeoIP.dat"]))
        XCTAssertEqual(try Data(contentsOf: dataDir.appendingPathComponent("GeoIP.dat")), customValidGeoIP)

        // 3. Truncated/corrupt GeoSite.dat (< 64 KiB) -> replaced atomically, valid GeoIP.dat untouched.
        try Data(repeating: 0x01, count: 1024).write(to: dataDir.appendingPathComponent("GeoSite.dat"))
        let report3 = try GeoDataSeeder.seedIfNeeded(into: dataDir, bundledDirectory: bundleDir)
        XCTAssertEqual(report3.seededFiles, ["GeoSite.dat"])
        XCTAssertEqual(report3.alreadyValidFiles, ["GeoIP.dat"])
        XCTAssertEqual(try Data(contentsOf: dataDir.appendingPathComponent("GeoSite.dat")), validGeoSite)
        XCTAssertEqual(try Data(contentsOf: dataDir.appendingPathComponent("GeoIP.dat")), customValidGeoIP)
    }

    func testGeoDataSeederDerivesResourcesFromMihomoBinaryPath() throws {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("aurelix-geo-bundle-\(UUID().uuidString)", isDirectory: true)
        let helpersDir = tempRoot.appendingPathComponent("Aurelix.app/Contents/Helpers", isDirectory: true)
        let resourcesDir = tempRoot.appendingPathComponent("Aurelix.app/Contents/Resources", isDirectory: true)
        let dataDir = tempRoot.appendingPathComponent("tun-data", isDirectory: true)
        try fm.createDirectory(at: helpersDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: resourcesDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempRoot) }

        let binaryPath = helpersDir.appendingPathComponent("aurelix-core").path
        let payload = Data(repeating: 0xAB, count: Int(GeoDataSeeder.minimumValidFileSize) + 64)
        try payload.write(to: resourcesDir.appendingPathComponent("GeoSite.dat"))
        try payload.write(to: resourcesDir.appendingPathComponent("GeoIP.dat"))

        let report = try GeoDataSeeder.seedIfNeeded(
            into: dataDir,
            derivedFromMihomoBinaryPath: binaryPath
        )
        XCTAssertEqual(Set(report.seededFiles), Set(["GeoSite.dat", "GeoIP.dat"]))
        XCTAssertTrue(GeoDataSeeder.isValidGeoDataFile(at: dataDir.appendingPathComponent("GeoSite.dat")))
        XCTAssertTrue(GeoDataSeeder.isValidGeoDataFile(at: dataDir.appendingPathComponent("GeoIP.dat")))
    }

    func testProcessManagerFailsFastWhenKernelExitsEarlyAndSeedsGeoData() async throws {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("aurelix-proc-test-\(UUID().uuidString)", isDirectory: true)
        let dataDir = tempRoot.appendingPathComponent("data", isDirectory: true)
        let bundleDir = tempRoot.appendingPathComponent("bundle", isDirectory: true)
        try fm.createDirectory(at: bundleDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempRoot) }

        let payload = Data(repeating: 0xCD, count: Int(GeoDataSeeder.minimumValidFileSize) + 64)
        try payload.write(to: bundleDir.appendingPathComponent("GeoSite.dat"))
        try payload.write(to: bundleDir.appendingPathComponent("GeoIP.dat"))

        let fakeBinary = tempRoot.appendingPathComponent("fake-mihomo.sh")
        let script = """
        #!/bin/sh
        echo "fatal: simulated invalid config" >&2
        exit 2
        """
        try script.write(to: fakeBinary, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fakeBinary.path)

        let sockPath = "/tmp/aurelix-early-\(UUID().uuidString.prefix(8)).sock"
        let paths = AppPaths(applicationSupportDirectory: dataDir, userSocketPath: sockPath)
        let manager = MihomoProcessManager(
            paths: paths,
            binaryURLProvider: { fakeBinary },
            geoDataSourceDirectory: bundleDir
        )

        let startTime = Date()
        do {
            _ = try await manager.start(readinessTimeout: 5.0)
            XCTFail("Expected start() to fail when fake kernel exits immediately.")
        } catch let error as AurelixError {
            let elapsed = Date().timeIntervalSince(startTime)
            XCTAssertLessThan(elapsed, 2.0, "Should detect early process exit immediately instead of waiting for 5s timeout.")
            guard case .kernelStartFailed(let reason) = error else {
                XCTFail("Expected kernelStartFailed, got \(error)")
                return
            }
            XCTAssertTrue(reason.contains("status 2"), "Expected exit status in error: \(reason)")
            XCTAssertTrue(reason.contains("simulated invalid config"), "Expected captured stderr output in error: \(reason)")
        }

        // Verify geodata seeding occurred before launching the kernel.
        XCTAssertTrue(GeoDataSeeder.isValidGeoDataFile(at: dataDir.appendingPathComponent("GeoSite.dat")))
        XCTAssertTrue(GeoDataSeeder.isValidGeoDataFile(at: dataDir.appendingPathComponent("GeoIP.dat")))
    }

    func testConfigBuilderEmitsDisabledTunBlockWhenIncludeTunConfigIsTrue() throws {
        let source = """
        proxies:
          - name: Test
            type: ss
        rules:
          - MATCH,DIRECT
        """
        let runtime = try MihomoConfigBuilder.buildRuntimeConfig(
            from: source,
            options: MihomoRuntimeOptions(
                mixedPort: 7890,
                socketPath: "/var/run/aurelix-mihomo.sock",
                tunEnabled: false,
                includeTunConfig: true
            )
        )
        XCTAssertTrue(runtime.contains("tun:\n  enable: false\n  stack: system"))
        XCTAssertTrue(runtime.contains("dns-hijack:"))
        XCTAssertTrue(runtime.contains("external-controller-unix: \"/var/run/aurelix-mihomo.sock\""))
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
