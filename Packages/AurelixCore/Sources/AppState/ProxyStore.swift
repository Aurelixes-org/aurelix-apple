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

    private let defaults: UserDefaults
    private static let favoritesDefaultsKey = "aurelix.proxies.favorites"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.favoritesDefaultsKey),
           let decoded = try? JSONDecoder().decode([FavoriteProxyNode].self, from: data) {
            self.favoriteNodes = decoded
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

    public func refresh(using client: MihomoClient) async throws {
        isLoading = true
        defer { isLoading = false }

        let response = try await client.getProxies()
        nodesByName = response.proxies

        var discoveredGroups = response.proxies.values.filter { node in
            node.isGroup && node.name != "GLOBAL"
        }
        discoveredGroups.sort { lhs, rhs in
            if lhs.name == "PROXY" { return true }
            if rhs.name == "PROXY" { return false }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
        if let globalGroup = response.proxies["GLOBAL"], globalGroup.isGroup {
            discoveredGroups.append(globalGroup)
        }
        groups = discoveredGroups

        for (name, node) in response.proxies {
            if let delay = node.latestDelay, delay > 0 {
                delays[name] = delay
            }
        }
    }

    public func select(proxy: String, in group: String, using client: MihomoClient) async throws {
        try await client.selectProxy(group: group, proxy: proxy)
        try await refresh(using: client)
    }

    public func testGroupDelay(group: String, using client: MihomoClient) async throws {
        testingGroupName = group
        defer { testingGroupName = nil }
        let results = try await client.testGroupDelay(group: group)
        for (name, delay) in results {
            delays[name] = delay
        }
    }

    public func testProxyDelay(name: String, using client: MihomoClient) async throws {
        testingProxyName = name
        defer { testingProxyName = nil }
        let delay = try await client.testProxyDelay(name: name)
        delays[name] = delay
    }

    public func clear() {
        groups = []
        nodesByName = [:]
        delays = [:]
    }

    private func persistFavorites() {
        if let data = try? JSONEncoder().encode(favoriteNodes) {
            defaults.set(data, forKey: Self.favoritesDefaultsKey)
        }
    }
}
