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
}

private final class MockSystemProxyBackend: SystemProxyBackend, @unchecked Sendable {
    private let lock = NSLock()
    private var states: [String: NetworkServiceProxyState]

    init(initialStates: [String: NetworkServiceProxyState]) {
        self.states = initialStates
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
}
