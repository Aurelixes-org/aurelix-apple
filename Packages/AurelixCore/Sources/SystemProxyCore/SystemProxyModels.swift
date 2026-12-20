import Foundation

public struct ProxyEndpointConfig: Codable, Sendable, Equatable {
    public let enabled: Bool
    public let host: String
    public let port: Int

    public init(enabled: Bool, host: String = "", port: Int = 0) {
        self.enabled = enabled
        self.host = host
        self.port = port
    }
}

public struct NetworkServiceProxyState: Codable, Sendable, Equatable {
    public let serviceName: String
    public let http: ProxyEndpointConfig
    public let https: ProxyEndpointConfig
    public let socks: ProxyEndpointConfig
    public let bypassDomains: [String]

    public init(
        serviceName: String,
        http: ProxyEndpointConfig,
        https: ProxyEndpointConfig,
        socks: ProxyEndpointConfig,
        bypassDomains: [String]
    ) {
        self.serviceName = serviceName
        self.http = http
        self.https = https
        self.socks = socks
        self.bypassDomains = bypassDomains
    }

    public func pointsTo(host: String, port: Int) -> Bool {
        let matchesHTTP = http.enabled && http.host == host && http.port == port
        let matchesHTTPS = https.enabled && https.host == host && https.port == port
        let matchesSOCKS = socks.enabled && socks.host == host && socks.port == port
        return matchesHTTP || matchesHTTPS || matchesSOCKS
    }
}

public struct SystemProxySnapshot: Codable, Sendable, Equatable {
    public let createdAt: Date
    public let appliedHost: String
    public let appliedPort: Int
    public let services: [NetworkServiceProxyState]

    public init(
        createdAt: Date = Date(),
        appliedHost: String,
        appliedPort: Int,
        services: [NetworkServiceProxyState]
    ) {
        self.createdAt = createdAt
        self.appliedHost = appliedHost
        self.appliedPort = appliedPort
        self.services = services
    }
}

public struct NetworkServiceDNSState: Codable, Sendable, Equatable {
    public let serviceName: String
    /// Empty array represents macOS DHCP / automatic DNS (`networksetup -setdnsservers <service> Empty`).
    public let dnsServers: [String]

    public init(serviceName: String, dnsServers: [String]) {
        self.serviceName = serviceName
        self.dnsServers = dnsServers
    }
}

public struct TunDNSSnapshot: Codable, Sendable, Equatable {
    public let createdAt: Date
    public let appliedDNSServers: [String]
    public let services: [NetworkServiceDNSState]

    public init(
        createdAt: Date = Date(),
        appliedDNSServers: [String],
        services: [NetworkServiceDNSState]
    ) {
        self.createdAt = createdAt
        self.appliedDNSServers = appliedDNSServers
        self.services = services
    }
}

public enum SystemProxyDefaults {
    /// Non-LAN Fake-IP gateway DNS address routed into `utun` so macOS `mDNSResponder`
    /// never bypasses Mihomo's `dns-hijack: any:53` via local router LAN/IPv6 DNS.
    public static let tunDNSServers: [String] = ["198.18.0.2"]

    public static let bypassDomains: [String] = [
        "localhost",
        "127.0.0.1",
        "::1",
        "10.0.0.0/8",
        "172.16.0.0/12",
        "192.168.0.0/16",
        "169.254.0.0/16",
        "*.local",
        "aurelixes.link",
    ]
}
