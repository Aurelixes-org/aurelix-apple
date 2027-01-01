import AurelixShared
import Foundation

public actor SystemProxyManager {
    private let paths: AppPaths
    private let backend: any SystemProxyBackend
    private var enabled = false
    private var tunDNSEnabled = false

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

    private nonisolated static func runBlocking<T: Sendable>(
        _ work: @escaping @Sendable () throws -> T
    ) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    continuation.resume(returning: try work())
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private nonisolated static func runBlocking<T: Sendable>(
        _ work: @escaping @Sendable () -> T
    ) async -> T {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: work())
            }
        }
    }

    /// Atomically persists the original system proxy snapshot BEFORE mutating any network service.
    public func enable(
        host: String = AppDefaults.Network.loopbackHost,
        port: Int,
        extraBypassDomains: [String] = []
    ) async throws {
        let paths = self.paths
        let backend = self.backend
        do {
            try await Self.runBlocking {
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
                } catch {
                    // Roll back immediately so partial application never leaves the user offline.
                    Self.restoreSynchronouslyIfNeeded(paths: paths, backend: backend, onlyIfMatchingApplied: false)
                    throw error
                }
            }
            enabled = true
            ProxyWatchdogController.shared.arm(paths: paths)
        } catch {
            enabled = false
            ProxyWatchdogController.shared.disarmIfIdle(paths: paths)
            throw error
        }
    }

    public func disable() async throws {
        defer { enabled = false }
        let paths = self.paths
        let backend = self.backend
        try await Self.runBlocking {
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
            ProxyWatchdogController.shared.disarmIfIdle(paths: paths)
            if let firstError {
                throw firstError
            }
        }
    }

    /// Startup recovery after crash / SIGKILL / power loss.
    /// Restores any snapshotted service whose active proxy or TUN DNS still points to Aurelix.
    /// Never touches snapshots that are actively managed by this running process.
    @discardableResult
    public func recoverStaleSnapshotIfNeeded() async -> Bool {
        let shouldRecoverProxy = !enabled
        let shouldRecoverDNS = !tunDNSEnabled
        guard shouldRecoverProxy || shouldRecoverDNS else {
            return false
        }
        let paths = self.paths
        let backend = self.backend
        return await Self.runBlocking {
            let recoveredProxy = shouldRecoverProxy && Self.restoreSynchronouslyIfNeeded(
                paths: paths,
                backend: backend,
                onlyIfMatchingApplied: true
            )
            let recoveredDNS = shouldRecoverDNS && Self.restoreTunDNSSynchronouslyIfNeeded(
                paths: paths,
                backend: backend,
                onlyIfMatchingApplied: true
            )
            return recoveredProxy || recoveredDNS
        }
    }

    // MARK: - TUN DNS Takeover & Safe Restoration

    /// Atomically persists the original DNS configuration BEFORE pointing active services
    /// to `198.18.0.2` so all macOS DNS queries enter `utun` and get hijacked by Mihomo Fake-IP.
    public func enableTunDNS(dnsServers: [String] = SystemProxyDefaults.tunDNSServers) async throws {
        let paths = self.paths
        let backend = self.backend
        do {
            try await Self.runBlocking {
                try paths.ensureDirectoriesExist()

                let activeServices = try backend.activeNetworkServices()
                let existingSnapshot = Self.loadDNSSnapshot(from: paths.tunDNSSnapshotFile)
                var preservedByService: [String: NetworkServiceDNSState] = [:]

                if let existingSnapshot {
                    for state in existingSnapshot.services {
                        preservedByService[state.serviceName] = state
                    }
                }

                for service in activeServices where preservedByService[service] == nil {
                    let currentDNS = try backend.readDNSServers(for: service)
                    // Never snapshot our own TUN DNS address as the "original" DNS.
                    let originalDNS = (currentDNS == dnsServers) ? [] : currentDNS
                    preservedByService[service] = NetworkServiceDNSState(
                        serviceName: service,
                        dnsServers: originalDNS
                    )
                }

                let snapshot = TunDNSSnapshot(
                    createdAt: existingSnapshot?.createdAt ?? Date(),
                    appliedDNSServers: dnsServers,
                    services: preservedByService.values.sorted { $0.serviceName < $1.serviceName }
                )
                try Self.saveDNSSnapshotAtomically(snapshot, to: paths.tunDNSSnapshotFile)

                do {
                    for service in activeServices {
                        try backend.applyDNSServers(dnsServers, for: service)
                    }
                    ProxyWatchdogController.shared.arm(paths: paths)
                } catch {
                    Self.restoreTunDNSSynchronouslyIfNeeded(paths: paths, backend: backend, onlyIfMatchingApplied: false)
                    ProxyWatchdogController.shared.disarmIfIdle(paths: paths)
                    throw error
                }
            }
            tunDNSEnabled = true
        } catch {
            tunDNSEnabled = false
            throw error
        }
    }

    public func disableTunDNS() async throws {
        defer { tunDNSEnabled = false }
        let paths = self.paths
        let backend = self.backend
        try await Self.runBlocking {
            var firstError: Error?

            if let snapshot = Self.loadDNSSnapshot(from: paths.tunDNSSnapshotFile) {
                for original in snapshot.services {
                    do {
                        try backend.applyDNSServers(original.dnsServers, for: original.serviceName)
                    } catch {
                        if firstError == nil { firstError = error }
                    }
                }
                try? FileManager.default.removeItem(at: paths.tunDNSSnapshotFile)
            } else if let activeServices = try? backend.activeNetworkServices() {
                // Fallback: even if the snapshot file is missing, clear any stale TUN DNS (198.18.0.2).
                for service in activeServices {
                    if let current = try? backend.readDNSServers(for: service),
                       current == SystemProxyDefaults.tunDNSServers {
                        do {
                            try backend.applyDNSServers([], for: service)
                        } catch {
                            if firstError == nil { firstError = error }
                        }
                    }
                }
            }

            // Flush macOS DNS cache so stale 198.18.x.x Fake-IP answers don't linger after leaving TUN.
            backend.flushDNSCache()
            ProxyWatchdogController.shared.disarmIfIdle(paths: paths)

            if let firstError {
                throw firstError
            }
        }
    }

    /// Synchronous DNS restoration safe for `applicationWillTerminate` and `SIGTERM`/`SIGINT` handlers.
    @discardableResult
    public nonisolated static func restoreTunDNSSynchronouslyIfNeeded(
        paths: AppPaths = .default,
        backend: any SystemProxyBackend = MacOSNetworkSetupBackend(),
        onlyIfMatchingApplied: Bool = false
    ) -> Bool {
        guard let snapshot = loadDNSSnapshot(from: paths.tunDNSSnapshotFile) else {
            return false
        }

        var restoredAny = false
        for original in snapshot.services {
            if onlyIfMatchingApplied {
                if let current = try? backend.readDNSServers(for: original.serviceName),
                   current != snapshot.appliedDNSServers {
                    continue
                }
            }
            if (try? backend.applyDNSServers(original.dnsServers, for: original.serviceName)) != nil {
                restoredAny = true
            }
        }

        try? FileManager.default.removeItem(at: paths.tunDNSSnapshotFile)
        return restoredAny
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
        let primaryOrder = (try? backend.activeNetworkServices()) ?? []
        let orderedServices = snapshot.services.sorted { lhs, rhs in
            let lIdx = primaryOrder.firstIndex(of: lhs.serviceName) ?? Int.max
            let rIdx = primaryOrder.firstIndex(of: rhs.serviceName) ?? Int.max
            if lIdx != rIdx { return lIdx < rIdx }
            return lhs.serviceName < rhs.serviceName
        }

        for original in orderedServices {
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

    private nonisolated static func saveDNSSnapshotAtomically(_ snapshot: TunDNSSnapshot, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(snapshot)
        try data.write(to: url, options: .atomic)
    }

    private nonisolated static func loadDNSSnapshot(from url: URL) -> TunDNSSnapshot? {
        guard FileManager.default.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url) else {
            return nil
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(TunDNSSnapshot.self, from: data)
    }
}
