import Foundation

/// Single Source of Truth (SSOT) for shared network, protocol, and timing defaults
/// across `App`, `MihomoCore`, `SystemProxyCore`, `AurelixService`, and `AppState`.
public enum AppDefaults {
    // MARK: - Network & DNS Defaults

    public enum Network {
        public static let loopbackHost = "127.0.0.1"
        public static let defaultMixedPort = 7890
        public static let validPortRange = 1024...65535
        public static let defaultLogLevel = "info"
        public static let defaultTunStack = "system"

        /// Fake-IP CIDR pool used by Mihomo TUN DNS hijacking.
        public static let fakeIPRange = "198.18.0.1/16"
        /// IPv4 prefixes belonging to `198.18.0.0/15` (RFC 2544 benchmark / Mihomo Fake-IP space).
        public static let fakeIPv4Prefixes: [String] = ["198.18.", "198.19."]

        /// Non-LAN Fake-IP gateway DNS address routed into `utun` so macOS `mDNSResponder`
        /// never bypasses Mihomo's `dns-hijack: any:53` via local router LAN/IPv6 DNS.
        public static let tunDNSServer = "198.18.0.2"
        public static let tunDNSServers: [String] = [tunDNSServer]

        /// Direct physical-NIC UDP DNS resolvers (used both as Mihomo `default-nameserver`
        /// and for Fake-IP-safe direct node latency probing).
        public static let defaultUpstreamDNSServers: [String] = [
            "223.5.5.5",
            "119.29.29.29",
        ]

        /// Upstream DoH resolvers used when the subscription YAML does not define a `dns:` block.
        public static let defaultDoHServers: [String] = [
            "https://doh.pub/dns-query",
            "https://dns.alidns.com/dns-query",
        ]

        /// Standard HTTP 204 connectivity / latency probe endpoint.
        public static let connectivityCheckURL = "https://www.gstatic.com/generate_204"

        /// Local/LAN bypass entries always included in macOS System Proxy ExceptionList.
        public static let localBypassEntries: [String] = [
            "localhost",
            loopbackHost,
            "::1",
            "10.0.0.0/8",
            "172.16.0.0/12",
            "192.168.0.0/16",
            "169.254.0.0/16",
            "*.local",
        ]

        /// Complete System Proxy bypass list combining local/LAN ranges with derived Aurelix domains.
        public static func defaultBypassDomains(
            environment: [String: String] = ProcessInfo.processInfo.environment,
            bundle: Bundle = .main
        ) -> [String] {
            var seen = Set<String>()
            var result: [String] = []
            for entry in localBypassEntries + AppEndpoints.selfBypassDomains(environment: environment, bundle: bundle) {
                if seen.insert(entry).inserted {
                    result.append(entry)
                }
            }
            return result
        }

        public static func isFakeIPv4(_ ipv4: String) -> Bool {
            fakeIPv4Prefixes.contains { ipv4.hasPrefix($0) }
        }
    }

    // MARK: - Protocol & Routing Constants

    public enum ProtocolConstants {
        /// Synced from `Contracts/manifest.json` (`@aurelix/contracts` packageVersion).
        public static let contractVersion = "0.1.0"
        public static let contractVersionHeader = "X-Contract-Version"
        public static let clientVersionHeader = "X-Client-Version"
        public static let userAgentPrefix = "Aurelix-macOS"

        public static let callbackScheme = "aurelix"
        public static let oauthRedirectURI = "\(callbackScheme)://auth/callback"
        public static let subscriptionClientName = "aurelix-macos"

        public static let defaultProxyGroupName = "PROXY"
        public static let directAction = "DIRECT"
        public static let rejectAction = "REJECT"
    }

    // MARK: - Timing & Timeout Policies

    public enum Timing {
        /// Active-connection heartbeat interval to detect remote device unbind / plan expiration.
        public static let connectionGuardIntervalSeconds: UInt64 = 30
        /// Minimum interval between automatic foreground / window-focus account refreshes.
        public static let foregroundSyncMinIntervalSeconds: TimeInterval = 15
        /// Background automatic subscription refresh interval.
        public static let subscriptionAutoSyncIntervalSeconds: TimeInterval = 3600

        /// Control API HTTP request timeout.
        public static let apiHTTPTimeoutSeconds: TimeInterval = 20
        /// Direct subscription YAML download timeout.
        public static let directSubscriptionTimeoutSeconds: TimeInterval = 25
        /// Access token expiration proactive refresh leeway.
        public static let tokenExpiryLeewaySeconds: TimeInterval = 60

        /// Mihomo kernel startup & UDS readiness timeouts.
        public static let kernelReadinessTimeoutSeconds: TimeInterval = 15.0
        public static let kernelReadinessProbeTimeoutSeconds: TimeInterval = 2.0
        public static let kernelReconnectTimeoutSeconds: TimeInterval = 4.0
        public static let kernelQuickProbeTimeoutSeconds: TimeInterval = 1.5
        public static let kernelGracefulStopTimeoutSeconds: TimeInterval = 2.0
        public static let kernelPollIntervalNanoseconds: UInt64 = 20_000_000
        public static let kernelExitPollIntervalNanoseconds: UInt64 = 50_000_000

        /// Privileged Helper IPC & daemon startup timeouts.
        public static let helperPingTimeoutSeconds: TimeInterval = 3.0
        public static let helperStartMihomoTimeoutSeconds: TimeInterval = 25.0
        public static let helperStopMihomoTimeoutSeconds: TimeInterval = 10.0
        public static let helperInstallReadyTimeoutSeconds: TimeInterval = 8.0
        public static let helperMihomoSocketReadyTimeoutSeconds: TimeInterval = 15.0
        /// Backoff schedule for transient Helper UDS connection failures (e.g. post-reboot launchd warm-up).
        public static let helperRetryDelaysNanoseconds: [UInt64] = [
            150_000_000,
            300_000_000,
            600_000_000,
            1_000_000_000,
        ]

        /// Mihomo UDS control plane & latency probe timeouts.
        public static let mihomoUDSRequestTimeoutSeconds: TimeInterval = 15
        public static let proxyDelayTimeoutMs: Int = 5000
        public static let directDNSProbeTimeoutMs: Int = 1500
    }
}
