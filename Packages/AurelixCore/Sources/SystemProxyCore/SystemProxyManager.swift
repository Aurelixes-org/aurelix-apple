import AurelixShared
import Foundation

public actor SystemProxyManager {
    private let paths: AppPaths
    private let backend: any SystemProxyBackend
    private var enabled = false

    public init(
        paths: AppPaths = .default,
        backend: any SystemProxyBackend = MacOSNetworkSetupBackend()
    ) {
        self.paths = paths
        self.backend = backend
    }

    public var isEnabled: Bool {
        enabled
    }

    /// Atomically persists the original system proxy snapshot BEFORE mutating any network service.
    public func enable(
        host: String = "127.0.0.1",
        port: Int,
        extraBypassDomains: [String] = []
    ) throws {
        try paths.ensureDirectoriesExist()

        let activeServices = try backend.activeNetworkServices()
        let existingSnapshot = Self.loadSnapshot(from: paths.proxySnapshotFile)
        var preservedByService: [String: NetworkServiceProxyState] = [:]

        if let existingSnapshot {
            for state in existingSnapshot.services {
                preservedByService[state.serviceName] = state
            }
        }

        for service in activeServices where preservedByService[service] == nil {
            let original = try backend.readProxyState(for: service)
            preservedByService[service] = original
        }

        let snapshot = SystemProxySnapshot(
            createdAt: existingSnapshot?.createdAt ?? Date(),
            appliedHost: host,
            appliedPort: port,
            services: preservedByService.values.sorted { $0.serviceName < $1.serviceName }
        )
        try Self.saveSnapshotAtomically(snapshot, to: paths.proxySnapshotFile)

        var bypass = SystemProxyDefaults.bypassDomains
        for domain in extraBypassDomains where !bypass.contains(domain) {
            bypass.append(domain)
        }

        let endpoint = ProxyEndpointConfig(enabled: true, host: host, port: port)
        do {
            for service in activeServices {
                let targetState = NetworkServiceProxyState(
                    serviceName: service,
                    http: endpoint,
                    https: endpoint,
                    socks: endpoint,
                    bypassDomains: bypass
                )
                try backend.applyProxyState(targetState)
            }
            enabled = true
        } catch {
            // Roll back immediately so partial application never leaves the user offline.
            Self.restoreSynchronouslyIfNeeded(paths: paths, backend: backend, onlyIfMatchingApplied: false)
            enabled = false
            throw error
        }
    }

    public func disable() throws {
        defer { enabled = false }
        guard let snapshot = Self.loadSnapshot(from: paths.proxySnapshotFile) else {
            return
        }

        var firstError: Error?
        for original in snapshot.services {
            do {
                try backend.applyProxyState(original)
            } catch {
                if firstError == nil { firstError = error }
            }
        }

        try? FileManager.default.removeItem(at: paths.proxySnapshotFile)
        if let firstError {
            throw firstError
        }
    }

    /// Startup recovery after crash / SIGKILL / power loss.
    /// Restores any snapshotted service whose active proxy still points to Aurelix's loopback port.
    @discardableResult
    public func recoverStaleSnapshotIfNeeded() -> Bool {
        let recovered = Self.restoreSynchronouslyIfNeeded(
            paths: paths,
            backend: backend,
            onlyIfMatchingApplied: true
        )
        enabled = false
        return recovered
    }

    /// Synchronous restoration safe for `applicationWillTerminate` and `SIGTERM`/`SIGINT` handlers.
    @discardableResult
    public nonisolated static func restoreSynchronouslyIfNeeded(
        paths: AppPaths = .default,
        backend: any SystemProxyBackend = MacOSNetworkSetupBackend(),
        onlyIfMatchingApplied: Bool = false
    ) -> Bool {
        guard let snapshot = loadSnapshot(from: paths.proxySnapshotFile) else {
            return false
        }

        var restoredAny = false
        for original in snapshot.services {
            if onlyIfMatchingApplied {
                if let current = try? backend.readProxyState(for: original.serviceName),
                   !current.pointsTo(host: snapshot.appliedHost, port: snapshot.appliedPort) {
                    continue
                }
            }
            if (try? backend.applyProxyState(original)) != nil {
                restoredAny = true
            }
        }

        try? FileManager.default.removeItem(at: paths.proxySnapshotFile)
        return restoredAny
    }

    // MARK: - Snapshot Persistence

    private nonisolated static func saveSnapshotAtomically(_ snapshot: SystemProxySnapshot, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(snapshot)
        try data.write(to: url, options: .atomic)
    }

    private nonisolated static func loadSnapshot(from url: URL) -> SystemProxySnapshot? {
        guard FileManager.default.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url) else {
            return nil
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(SystemProxySnapshot.self, from: data)
    }
}
