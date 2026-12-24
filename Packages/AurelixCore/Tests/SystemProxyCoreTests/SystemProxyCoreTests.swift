import AurelixShared
import Foundation
@testable import SystemProxyCore
import XCTest

final class SystemProxyCoreTests: XCTestCase {
    func testNetworkSetupOutputParser() {
        let enabledOutput = """
        Enabled: Yes
        Server: 127.0.0.1
        Port: 7890
        Authenticated Proxy Enabled: 0
        """
        let parsed = NetworkSetupOutputParser.parseProxyEndpoint(enabledOutput)
        XCTAssertEqual(parsed, ProxyEndpointConfig(enabled: true, host: "127.0.0.1", port: 7890))

        let emptyBypass = "There aren't any bypass domains set on Wi-Fi.\n"
        XCTAssertEqual(NetworkSetupOutputParser.parseBypassDomains(emptyBypass), [])

        let populatedBypass = "localhost\n127.0.0.1\naurelixes.link\n"
        XCTAssertEqual(
            NetworkSetupOutputParser.parseBypassDomains(populatedBypass),
            ["localhost", "127.0.0.1", "aurelixes.link"]
        )

        let emptyDNS = "There aren't any DNS Servers set on Wi-Fi.\n"
        XCTAssertEqual(NetworkSetupOutputParser.parseDNSServers(emptyDNS), [])

        let populatedDNS = "198.18.0.2\n"
        XCTAssertEqual(NetworkSetupOutputParser.parseDNSServers(populatedDNS), ["198.18.0.2"])
    }

    func testTunDNSEnableDisableAndCrashRecovery() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("aurelix-tun-dns-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let paths = AppPaths(applicationSupportDirectory: tempDir)
        let original = NetworkServiceProxyState(
            serviceName: "Wi-Fi",
            http: ProxyEndpointConfig(enabled: false),
            https: ProxyEndpointConfig(enabled: false),
            socks: ProxyEndpointConfig(enabled: false),
            bypassDomains: []
        )
        let backend = MockSystemProxyBackend(initialStates: ["Wi-Fi": original], initialDNS: ["Wi-Fi": []])
        let manager = SystemProxyManager(paths: paths, backend: backend)

        try await manager.enableTunDNS()
        XCTAssertTrue(FileManager.default.fileExists(atPath: paths.tunDNSSnapshotFile.path))
        XCTAssertEqual(try backend.readDNSServers(for: "Wi-Fi"), ["198.18.0.2"])

        try await manager.disableTunDNS()
        XCTAssertFalse(FileManager.default.fileExists(atPath: paths.tunDNSSnapshotFile.path))
        XCTAssertEqual(try backend.readDNSServers(for: "Wi-Fi"), [])

        // Simulate crash with stale TUN DNS snapshot
        try await manager.enableTunDNS()
        let restarted = SystemProxyManager(paths: paths, backend: backend)
        let recovered = await restarted.recoverStaleSnapshotIfNeeded()
        XCTAssertTrue(recovered)
        XCTAssertEqual(try backend.readDNSServers(for: "Wi-Fi"), [])

        // Simulate user manually switching DNS to 8.8.8.8 while Aurelix was dead (must not clobber)
        try await manager.enableTunDNS()
        try backend.applyDNSServers(["8.8.8.8"], for: "Wi-Fi")
        let recoveredAfterManualEdit = await restarted.recoverStaleSnapshotIfNeeded()
        XCTAssertFalse(recoveredAfterManualEdit)
        XCTAssertEqual(try backend.readDNSServers(for: "Wi-Fi"), ["8.8.8.8"])
    }

    func testEnablePersistsSnapshotAndDisableRestoresOriginal() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("aurelix-proxy-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let paths = AppPaths(applicationSupportDirectory: tempDir)
        let original = NetworkServiceProxyState(
            serviceName: "Wi-Fi",
            http: ProxyEndpointConfig(enabled: false),
            https: ProxyEndpointConfig(enabled: false),
            socks: ProxyEndpointConfig(enabled: false),
            bypassDomains: ["*.local", "169.254/16"]
        )
        let backend = MockSystemProxyBackend(initialStates: ["Wi-Fi": original])
        let manager = SystemProxyManager(paths: paths, backend: backend)

        try await manager.enable(host: "127.0.0.1", port: 7890)

        XCTAssertTrue(FileManager.default.fileExists(atPath: paths.proxySnapshotFile.path))
        let applied = try backend.readProxyState(for: "Wi-Fi")
        XCTAssertEqual(applied.http, ProxyEndpointConfig(enabled: true, host: "127.0.0.1", port: 7890))
        XCTAssertEqual(applied.https, ProxyEndpointConfig(enabled: true, host: "127.0.0.1", port: 7890))
        XCTAssertEqual(applied.socks, ProxyEndpointConfig(enabled: true, host: "127.0.0.1", port: 7890))
        XCTAssertTrue(applied.bypassDomains.contains("aurelixes.link"))

        try await manager.disable()

        XCTAssertFalse(FileManager.default.fileExists(atPath: paths.proxySnapshotFile.path))
        XCTAssertEqual(try backend.readProxyState(for: "Wi-Fi"), original)
    }

    func testStaleSnapshotRecoveryRestoresOnlyWhenStillPointingToAurelix() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("aurelix-recovery-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let paths = AppPaths(applicationSupportDirectory: tempDir)
        let original = NetworkServiceProxyState(
            serviceName: "Wi-Fi",
            http: ProxyEndpointConfig(enabled: false),
            https: ProxyEndpointConfig(enabled: false),
            socks: ProxyEndpointConfig(enabled: false),
            bypassDomains: ["localhost"]
        )
        let backend = MockSystemProxyBackend(initialStates: ["Wi-Fi": original])
        let firstManager = SystemProxyManager(paths: paths, backend: backend)

        // Simulate enabling proxy and then crashing (SIGKILL) without calling disable().
        try await firstManager.enable(host: "127.0.0.1", port: 7890)
        XCTAssertTrue(FileManager.default.fileExists(atPath: paths.proxySnapshotFile.path))

        // Next launch: fresh manager recovers stale snapshot.
        let restartedManager = SystemProxyManager(paths: paths, backend: backend)
        let recovered = await restartedManager.recoverStaleSnapshotIfNeeded()
        XCTAssertTrue(recovered)
        XCTAssertFalse(FileManager.default.fileExists(atPath: paths.proxySnapshotFile.path))
        XCTAssertEqual(try backend.readProxyState(for: "Wi-Fi"), original)
    }

    func testStaleSnapshotRecoveryDoesNotClobberUserModifiedProxy() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("aurelix-noclobber-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let paths = AppPaths(applicationSupportDirectory: tempDir)
        let original = NetworkServiceProxyState(
            serviceName: "Wi-Fi",
            http: ProxyEndpointConfig(enabled: false),
            https: ProxyEndpointConfig(enabled: false),
            socks: ProxyEndpointConfig(enabled: false),
            bypassDomains: []
        )
        let backend = MockSystemProxyBackend(initialStates: ["Wi-Fi": original])
        let firstManager = SystemProxyManager(paths: paths, backend: backend)
        try await firstManager.enable(host: "127.0.0.1", port: 7890)

        // Simulate user manually switching to a corporate proxy while Aurelix was dead.
        let corporate = NetworkServiceProxyState(
            serviceName: "Wi-Fi",
            http: ProxyEndpointConfig(enabled: true, host: "proxy.corp.local", port: 8080),
            https: ProxyEndpointConfig(enabled: true, host: "proxy.corp.local", port: 8080),
            socks: ProxyEndpointConfig(enabled: false),
            bypassDomains: ["*.corp.local"]
        )
        try backend.applyProxyState(corporate)

        let restartedManager = SystemProxyManager(paths: paths, backend: backend)
        let recovered = await restartedManager.recoverStaleSnapshotIfNeeded()
        XCTAssertFalse(recovered)
        XCTAssertEqual(try backend.readProxyState(for: "Wi-Fi"), corporate)
    }

    func testDisableTunDNSClearsStaleTunDNSWithoutSnapshotAndFlushesCache() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("aurelix-tun-fallback-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let paths = AppPaths(applicationSupportDirectory: tmp)

        let backend = MockSystemProxyBackend(
            initialStates: [
                "Wi-Fi": NetworkServiceProxyState(
                    serviceName: "Wi-Fi",
                    http: ProxyEndpointConfig(enabled: false, host: "", port: 0),
                    https: ProxyEndpointConfig(enabled: false, host: "", port: 0),
                    socks: ProxyEndpointConfig(enabled: false, host: "", port: 0),
                    bypassDomains: []
                ),
            ],
            initialDNS: [
                "Wi-Fi": SystemProxyDefaults.tunDNSServers,
            ]
        )

        let manager = SystemProxyManager(paths: paths, backend: backend)
        try await manager.disableTunDNS()

        XCTAssertEqual(try backend.readDNSServers(for: "Wi-Fi"), [String]())
        XCTAssertEqual(backend.flushCount, 1)
    }

    func testRecoverStaleSnapshotSkipsActiveProxyAndTunDNS() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("aurelix-active-guard-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let paths = AppPaths(applicationSupportDirectory: tempDir)
        let original = NetworkServiceProxyState(
            serviceName: "Wi-Fi",
            http: ProxyEndpointConfig(enabled: false),
            https: ProxyEndpointConfig(enabled: false),
            socks: ProxyEndpointConfig(enabled: false),
            bypassDomains: []
        )
        let backend = MockSystemProxyBackend(initialStates: ["Wi-Fi": original], initialDNS: ["Wi-Fi": []])
        let manager = SystemProxyManager(paths: paths, backend: backend)

        try await manager.enable(host: "127.0.0.1", port: 7890)
        try await manager.enableTunDNS()

        // Calling recovery on the same active manager (e.g. if window lifecycle re-triggers bootstrap)
        // must NOT wipe live proxy settings, TUN DNS, or snapshot files.
        let recovered = await manager.recoverStaleSnapshotIfNeeded()
        XCTAssertFalse(recovered)
        XCTAssertTrue(FileManager.default.fileExists(atPath: paths.proxySnapshotFile.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: paths.tunDNSSnapshotFile.path))

        let liveProxy = try backend.readProxyState(for: "Wi-Fi")
        XCTAssertEqual(liveProxy.http, ProxyEndpointConfig(enabled: true, host: "127.0.0.1", port: 7890))
        XCTAssertEqual(liveProxy.https, ProxyEndpointConfig(enabled: true, host: "127.0.0.1", port: 7890))
        XCTAssertEqual(liveProxy.socks, ProxyEndpointConfig(enabled: true, host: "127.0.0.1", port: 7890))
        XCTAssertEqual(try backend.readDNSServers(for: "Wi-Fi"), SystemProxyDefaults.tunDNSServers)
    }

    func testMacOSBackendFastSystemConfigurationReads() throws {
        let backend = MacOSNetworkSetupBackend()
        let start = CFAbsoluteTimeGetCurrent()
        let services = try backend.activeNetworkServices()
        XCTAssertFalse(services.isEmpty)
        for service in services {
            let proxyState = try backend.readProxyState(for: service)
            XCTAssertEqual(proxyState.serviceName, service)
            _ = try backend.readDNSServers(for: service)
        }
        let elapsedMs = (CFAbsoluteTimeGetCurrent() - start) * 1000.0
        // SystemConfiguration in-process reads must stay well under 250ms (vs ~1.3s via networksetup).
        XCTAssertLessThan(elapsedMs, 250.0, "Expected fast SCPreferences reads, took \(elapsedMs)ms")
    }
}

private final class MockSystemProxyBackend: SystemProxyBackend, @unchecked Sendable {
    private let lock = NSLock()
    private var states: [String: NetworkServiceProxyState]
    private var dnsByService: [String: [String]]
    private var _flushCount = 0

    var flushCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return _flushCount
    }

    init(
        initialStates: [String: NetworkServiceProxyState],
        initialDNS: [String: [String]] = [:]
    ) {
        self.states = initialStates
        self.dnsByService = initialDNS
    }

    func activeNetworkServices() throws -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return Array(states.keys).sorted()
    }

    func readProxyState(for serviceName: String) throws -> NetworkServiceProxyState {
        lock.lock()
        defer { lock.unlock() }
        guard let state = states[serviceName] else {
            throw AurelixError.systemProxyFailed("Unknown service \(serviceName)")
        }
        return state
    }

    func applyProxyState(_ state: NetworkServiceProxyState) throws {
        lock.lock()
        states[state.serviceName] = state
        lock.unlock()
    }

    func readDNSServers(for serviceName: String) throws -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return dnsByService[serviceName] ?? []
    }

    func applyDNSServers(_ servers: [String], for serviceName: String) throws {
        lock.lock()
        dnsByService[serviceName] = servers
        lock.unlock()
    }

    func flushDNSCache() {
        lock.lock()
        _flushCount += 1
        lock.unlock()
    }
}
