import AurelixShared
import Foundation
import MihomoCore

public struct FavoriteProxyNode: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var id: String { "\(groupName)::\(proxyName)" }
    public let groupName: String
    public let proxyName: String

    public init(groupName: String, proxyName: String) {
        self.groupName = groupName
        self.proxyName = proxyName
    }
}

@MainActor
public final class ProxyStore: ObservableObject {
    @Published public private(set) var groups: [MihomoProxyNode] = []
    @Published public private(set) var nodesByName: [String: MihomoProxyNode] = [:]
    @Published public private(set) var delays: [String: Int] = [:]
    @Published public private(set) var isLoading = false
    @Published public private(set) var testingGroupName: String?
    @Published public private(set) var testingProxyName: String?
    @Published public private(set) var favoriteNodes: [FavoriteProxyNode] = []
    @Published public private(set) var selectedProxiesByGroup: [String: String] = [:]
    public private(set) var endpointsByName: [String: MihomoYAMLProxyParser.ParsedProxyEndpoint] = [:]

    private let defaults: UserDefaults
    private static let favoritesDefaultsKey = "aurelix.proxies.favorites"
    private static let selectedByGroupDefaultsKey = "aurelix.proxies.selectedByGroup"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.favoritesDefaultsKey),
           let decoded = try? JSONDecoder().decode([FavoriteProxyNode].self, from: data) {
            self.favoriteNodes = decoded
        }
        if let data = defaults.data(forKey: Self.selectedByGroupDefaultsKey),
           let decoded = try? JSONDecoder().decode([String: String].self, from: data) {
            self.selectedProxiesByGroup = decoded
        }
    }

    public func isFavorite(proxy: String, in group: String) -> Bool {
        favoriteNodes.contains(FavoriteProxyNode(groupName: group, proxyName: proxy))
    }

    public func toggleFavorite(proxy: String, in group: String) {
        let item = FavoriteProxyNode(groupName: group, proxyName: proxy)
        if let idx = favoriteNodes.firstIndex(of: item) {
            favoriteNodes.remove(at: idx)
        } else {
            favoriteNodes.append(item)
        }
        persistFavorites()
    }

    /// Populates groups & nodes directly from a downloaded Mihomo YAML subscription
    /// so users can browse and pre-select nodes before starting the kernel.
    public func loadFromYAML(_ yaml: String) {
        let parsed = MihomoYAMLProxyParser.parse(yaml: yaml)
        var updatedNodes = parsed.nodesByName

        let hydratedGroups: [MihomoProxyNode] = parsed.groups.map { group in
            let members = group.all ?? []
            let saved = selectedProxiesByGroup[group.name]
            let resolvedNow = (saved != nil && members.contains(saved!)) ? saved : group.now
            let hydrated = MihomoProxyNode(
                name: group.name,
                type: group.type,
                now: resolvedNow,
                all: members,
                alive: group.alive,
                history: group.history
            )
            updatedNodes[hydrated.name] = hydrated
            return hydrated
        }

        endpointsByName = parsed.endpointsByName
        nodesByName = updatedNodes
        groups = sortGroups(hydratedGroups)
    }

    /// Updates parsed direct endpoints from YAML without overwriting live Mihomo runtime groups.
    public func loadEndpointsFromYAML(_ yaml: String) {
        let parsed = MihomoYAMLProxyParser.parse(yaml: yaml)
        endpointsByName = parsed.endpointsByName
    }

    /// Updates node selection locally when the kernel is not running;
    /// the selection is persisted and applied automatically when connecting.
    public func selectOffline(proxy: String, in groupName: String) {
        selectedProxiesByGroup[groupName] = proxy
        persistSelectedByGroup()

        groups = groups.map { group in
            guard group.name == groupName else { return group }
            let updated = MihomoProxyNode(
                name: group.name,
                type: group.type,
                now: proxy,
                all: group.all,
                alive: group.alive,
                history: group.history
            )
            nodesByName[group.name] = updated
            return updated
        }
    }

    /// Pushes any pre-selected offline choices to the running Mihomo kernel.
    public func applySavedSelections(using client: MihomoClient) async {
        guard !selectedProxiesByGroup.isEmpty else { return }
        guard let response = try? await client.getProxies() else { return }

        for (groupName, proxyName) in selectedProxiesByGroup {
            guard let group = response.proxies[groupName],
                  let members = group.all,
                  members.contains(proxyName),
                  group.now != proxyName else {
                continue
            }
            try? await client.selectProxy(group: groupName, proxy: proxyName)
        }
    }

    /// Single-pass post-start synchronization: fetches `/proxies` once, pushes any saved
    /// offline node selections that differ from Mihomo's defaults, updates local state
    /// without a redundant second `GET /proxies`, and ensures `GLOBAL` routes via `Proxy`.
    public func syncAfterKernelStart(using client: MihomoClient) async {
        isLoading = true
        defer { isLoading = false }

        guard let response = try? await client.getProxies() else { return }

        var proxies = response.proxies
        var pendingSelections: [(groupName: String, proxyName: String)] = []
        for (groupName, proxyName) in selectedProxiesByGroup {
            guard let group = proxies[groupName],
                  let members = group.all,
                  members.contains(proxyName),
                  group.now != proxyName else {
                continue
            }
            pendingSelections.append((groupName, proxyName))
        }

        if !pendingSelections.isEmpty {
            let appliedGroups = await withTaskGroup(of: (String, String)?.self) { group in
                for item in pendingSelections {
                    group.addTask {
                        do {
                            try await client.selectProxy(group: item.groupName, proxy: item.proxyName)
                            return item
                        } catch {
                            return nil
                        }
                    }
                }
                var applied: [(String, String)] = []
                for await result in group {
                    if let result {
                        applied.append(result)
                    }
                }
                return applied
            }

            for (groupName, proxyName) in appliedGroups {
                if let existing = proxies[groupName] {
                    proxies[groupName] = MihomoProxyNode(
                        name: existing.name,
                        type: existing.type,
                        now: proxyName,
                        all: existing.all,
                        alive: existing.alive,
                        history: existing.history
                    )
                }
            }
        }

        applyProxiesSnapshot(proxies)
        await ensureGlobalGroupUsesProxy(using: client)
    }

    public func refresh(using client: MihomoClient) async throws {
        isLoading = true
        defer { isLoading = false }

        let response = try await client.getProxies()
        applyProxiesSnapshot(response.proxies)
    }

    private func applyProxiesSnapshot(_ proxies: [String: MihomoProxyNode]) {
        nodesByName = proxies

        var discoveredGroups = proxies.values.filter { node in
            node.isGroup && node.name != "GLOBAL"
        }
        discoveredGroups = sortGroups(discoveredGroups)
        if let globalGroup = proxies["GLOBAL"], globalGroup.isGroup {
            discoveredGroups.append(globalGroup)
        }
        groups = discoveredGroups

        for (name, node) in proxies {
            if let delay = node.latestDelay, delay > 0 {
                delays[name] = delay
            }
        }
    }

    /// Ensures Mihomo's built-in `GLOBAL` selector routes through the primary proxy group
    /// (e.g. `Proxy`) instead of Mihomo's default `DIRECT`, so Global mode follows the user's
    /// selected node in `Proxy`. Respects any explicit non-DIRECT/REJECT choice the user made.
    public func ensureGlobalGroupUsesProxy(using client: MihomoClient) async {
        guard let globalGroup = groups.first(where: { $0.name == "GLOBAL" }),
              let members = globalGroup.all,
              !members.isEmpty else {
            return
        }

        let current = globalGroup.now?.uppercased() ?? ""
        guard current.isEmpty || current == "DIRECT" || current == "REJECT" else {
            return
        }

        let primaryGroupName = groups.first(where: { $0.name != "GLOBAL" })?.name
        let preferredTarget: String?
        if let primaryGroupName, members.contains(primaryGroupName) {
            preferredTarget = primaryGroupName
        } else if members.contains("Proxy") {
            preferredTarget = "Proxy"
        } else {
            preferredTarget = members.first { candidate in
                let upper = candidate.uppercased()
                return upper != "DIRECT" && upper != "REJECT" && upper != "GLOBAL"
            }
        }

        guard let target = preferredTarget else { return }
        try? await select(proxy: target, in: "GLOBAL", using: client)
    }

    public func select(proxy: String, in group: String, using client: MihomoClient) async throws {
        let previousNow = groups.first(where: { $0.name == group })?.now
        let previousSaved = selectedProxiesByGroup[group]

        // Optimistically update local selection immediately so UI switching is instant and smooth.
        selectedProxiesByGroup[group] = proxy
        persistSelectedByGroup()
        updateLocalGroupSelection(groupName: group, proxyName: proxy)

        do {
            try await client.selectProxy(group: group, proxy: proxy)
        } catch {
            // Roll back local state if Mihomo rejected the switch.
            if let previousSaved {
                selectedProxiesByGroup[group] = previousSaved
            } else {
                selectedProxiesByGroup.removeValue(forKey: group)
            }
            persistSelectedByGroup()
            if let previousNow {
                updateLocalGroupSelection(groupName: group, proxyName: previousNow)
            }
            throw error
        }
    }

    private func updateLocalGroupSelection(groupName: String, proxyName: String) {
        groups = groups.map { item in
            guard item.name == groupName else { return item }
            let updated = MihomoProxyNode(
                name: item.name,
                type: item.type,
                now: proxyName,
                all: item.all,
                alive: item.alive,
                history: item.history
            )
            nodesByName[item.name] = updated
            return updated
        }
    }

    /// Probes all members in `group` directly (local -> node 1-RTT: TCP connect for TCP nodes,
    /// QUIC Version Negotiation UDP probe for Hysteria2/TUIC) with controlled concurrency and live updates.
    public func testGroupDelayDirect(group: String, maxConcurrency: Int = 6) async {
        testingGroupName = group
        defer { testingGroupName = nil }

        let members = groups.first(where: { $0.name == group })?.all ?? []
        guard !members.isEmpty else { return }

        // Resolve each member to its concrete server:port endpoint (recursively unwrapping groups like Auto)
        var probeJobs: [(memberName: String, endpoint: MihomoYAMLProxyParser.ParsedProxyEndpoint?)] = []
        for member in members {
            let endpoint = resolveEndpoint(for: member)
            probeJobs.append((member, endpoint))
        }

        await withTaskGroup(of: (String, Int).self) { taskGroup in
            var nextIndex = 0
            let limit = max(1, min(maxConcurrency, probeJobs.count))

            for _ in 0..<limit {
                let job = probeJobs[nextIndex]
                nextIndex += 1
                taskGroup.addTask {
                    guard let ep = job.endpoint else { return (job.memberName, 0) }
                    let rtt = await DirectNodeLatencyProber.probe(endpoint: ep)
                    return (job.memberName, rtt)
                }
            }

            while let (name, rtt) = await taskGroup.next() {
                delays[name] = rtt
                if nextIndex < probeJobs.count {
                    let job = probeJobs[nextIndex]
                    nextIndex += 1
                    taskGroup.addTask {
                        guard let ep = job.endpoint else { return (job.memberName, 0) }
                        let rtt = await DirectNodeLatencyProber.probe(endpoint: ep)
                        return (job.memberName, rtt)
                    }
                }
            }
        }
    }

    /// Probes a single node (or group's currently active leaf node) directly from local to node.
    public func testProxyDelayDirect(name: String) async {
        testingProxyName = name
        defer { testingProxyName = nil }

        guard let endpoint = resolveEndpoint(for: name) else {
            delays[name] = 0
            return
        }
        let rtt = await DirectNodeLatencyProber.probe(endpoint: endpoint)
        delays[name] = rtt
    }

    private func resolveEndpoint(
        for nodeName: String,
        depth: Int = 0
    ) -> MihomoYAMLProxyParser.ParsedProxyEndpoint? {
        if let direct = endpointsByName[nodeName] {
            return direct
        }
        guard depth < 4, let node = nodesByName[nodeName], node.isGroup else {
            return nil
        }
        if let active = node.now {
            return resolveEndpoint(for: active, depth: depth + 1)
        }
        if let first = node.all?.first {
            return resolveEndpoint(for: first, depth: depth + 1)
        }
        return nil
    }

    public func testGroupDelay(group: String, using client: MihomoClient) async throws {
        testingGroupName = group
        defer { testingGroupName = nil }
        let results = try await client.testGroupDelay(group: group)
        let members = groups.first(where: { $0.name == group })?.all ?? []
        for member in members {
            if let delay = results[member] {
                delays[member] = delay
            } else {
                delays[member] = 0
            }
        }
        for (name, delay) in results {
            delays[name] = delay
        }
    }

    public func testProxyDelay(name: String, using client: MihomoClient) async throws {
        testingProxyName = name
        defer { testingProxyName = nil }
        do {
            let delay = try await client.testProxyDelay(name: name)
            delays[name] = delay
        } catch {
            delays[name] = 0
            throw error
        }
    }

    public func clear() {
        groups = []
        nodesByName = [:]
        delays = [:]
    }

    private func sortGroups(_ list: [MihomoProxyNode]) -> [MihomoProxyNode] {
        list.sorted { lhs, rhs in
            let lIsProxy = lhs.name.lowercased() == "proxy"
            let rIsProxy = rhs.name.lowercased() == "proxy"
            if lIsProxy != rIsProxy { return lIsProxy }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    private func persistFavorites() {
        if let data = try? JSONEncoder().encode(favoriteNodes) {
            defaults.set(data, forKey: Self.favoritesDefaultsKey)
        }
    }

    private func persistSelectedByGroup() {
        if let data = try? JSONEncoder().encode(selectedProxiesByGroup) {
            defaults.set(data, forKey: Self.selectedByGroupDefaultsKey)
        }
    }
}
