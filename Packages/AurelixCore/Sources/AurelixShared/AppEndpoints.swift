import Foundation

/// Single Source of Truth (SSOT) for all external Aurelix endpoints, portal links,
/// update feed URLs, and self-domain bypass / DNS filter derivations.
///
/// Resolution order (compile-time fixed via `Config/Endpoints.xcconfig` -> `Info.plist`,
/// with optional process environment overrides for CI/QA):
///   1. Process environment variable (`AURELIX_*`)
///   2. Build-time `Info.plist` key (populated from `Config/Endpoints.xcconfig`)
///   3. Compile-time fallback constants below
public enum AppEndpoints {
    // MARK: - Keys

    public static let apiBaseURLKey = "AURELIX_API_BASE_URL"
    public static let portalBaseURLKey = "AURELIX_PORTAL_BASE_URL"
    public static let registerURLKey = "AURELIX_REGISTER_URL"
    public static let pricingURLKey = "AURELIX_PRICING_URL"
    public static let updateFeedURLKey = "AURELIX_UPDATE_FEED_URL"
    public static let sparkleFeedInfoPlistKey = "SUFeedURL"
    public static let extraBypassDomainsKey = "AURELIX_EXTRA_BYPASS_DOMAINS"

    // MARK: - Compile-Time Defaults (must match `Config/Endpoints.xcconfig`)

    public static let defaultAPIBaseURL = URL(string: "https://portal.aurelixes.com")!
    public static let defaultUpdateFeedURL = URL(string: "https://releases.aurelixes.com/macos/appcast.xml")!
    public static let defaultExtraBypassDomains: [String] = ["aurelixes.link"]

    public static let oauthAuthorizePath = "auth/desktop"
    public static let registerPath = "register"
    public static let pricingPath = "pricing"

    // MARK: - Resolved URLs

    /// Control API base URL (trailing slash stripped).
    public static func apiBaseURL(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        bundle: Bundle = .main
    ) -> URL {
        resolveHTTPURL(
            envKey: apiBaseURLKey,
            plistKey: apiBaseURLKey,
            environment: environment,
            bundle: bundle
        ) ?? defaultAPIBaseURL
    }

    /// OAuth desktop authorization base URL (`<apiBaseURL>/auth/desktop`).
    public static func oauthAuthorizeBaseURL(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        bundle: Bundle = .main
    ) -> URL {
        apiBaseURL(environment: environment, bundle: bundle)
            .appendingPathComponent(oauthAuthorizePath)
    }

    /// Portal web base URL (defaults to `apiBaseURL` when not separately overridden).
    public static func portalBaseURL(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        bundle: Bundle = .main
    ) -> URL {
        resolveHTTPURL(
            envKey: portalBaseURLKey,
            plistKey: portalBaseURLKey,
            environment: environment,
            bundle: bundle
        ) ?? apiBaseURL(environment: environment, bundle: bundle)
    }

    /// Portal registration page URL (`<portalBaseURL>/register` unless explicitly overridden).
    public static func registerURL(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        bundle: Bundle = .main
    ) -> URL {
        resolveHTTPURL(
            envKey: registerURLKey,
            plistKey: registerURLKey,
            environment: environment,
            bundle: bundle
        ) ?? portalBaseURL(environment: environment, bundle: bundle)
            .appendingPathComponent(registerPath)
    }

    /// Portal pricing / plan purchase page URL (`<portalBaseURL>/pricing` unless explicitly overridden).
    public static func pricingURL(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        bundle: Bundle = .main
    ) -> URL {
        resolveHTTPURL(
            envKey: pricingURLKey,
            plistKey: pricingURLKey,
            environment: environment,
            bundle: bundle
        ) ?? portalBaseURL(environment: environment, bundle: bundle)
            .appendingPathComponent(pricingPath)
    }

    /// Sparkle 2 appcast feed URL (synced with `Info.plist`'s `SUFeedURL`).
    public static func updateFeedURL(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        bundle: Bundle = .main
    ) -> URL {
        resolveHTTPURL(
            envKey: updateFeedURLKey,
            plistKey: sparkleFeedInfoPlistKey,
            environment: environment,
            bundle: bundle
        ) ?? defaultUpdateFeedURL
    }

    // MARK: - Self-Domain Bypass & DNS Derivations

    /// Additional legacy/compatible domains that must always bypass the proxy.
    public static func extraBypassDomains(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        bundle: Bundle = .main
    ) -> [String] {
        let raw = environment[extraBypassDomainsKey]
            ?? (bundle.object(forInfoDictionaryKey: extraBypassDomainsKey) as? String)
        guard let raw else { return defaultExtraBypassDomains }
        let parsed = parseDomainList(raw)
        return parsed.isEmpty ? defaultExtraBypassDomains : parsed
    }

    /// Unique hostnames derived from active API, Portal, and Update Feed endpoints
    /// plus `extraBypassDomains` (excluding loopback and raw IP literals).
    public static func selfBypassDomains(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        bundle: Bundle = .main
    ) -> [String] {
        var candidates: [String] = []
        let urls = [
            apiBaseURL(environment: environment, bundle: bundle),
            portalBaseURL(environment: environment, bundle: bundle),
            updateFeedURL(environment: environment, bundle: bundle),
        ]
        for url in urls {
            if let host = normalizedDomainHost(url.host) {
                candidates.append(host)
            }
        }
        for domain in extraBypassDomains(environment: environment, bundle: bundle) {
            if let host = normalizedDomainHost(domain) {
                candidates.append(host)
            }
        }
        return deduplicatedPreservingOrder(candidates)
    }

    /// Mihomo `fake-ip-filter` patterns combining local LAN suffixes with derived Aurelix domains.
    public static func fakeIPFilterDomains(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        bundle: Bundle = .main
    ) -> [String] {
        var patterns = ["*.lan", "*.local"]
        for domain in selfBypassDomains(environment: environment, bundle: bundle) {
            patterns.append(domain)
            patterns.append("+.\(domain)")
        }
        return deduplicatedPreservingOrder(patterns)
    }

    /// Mihomo `nameserver-policy` domain keys (`+.domain`) for resolving Aurelix's own
    /// control/update domains directly via domestic/default DNS servers.
    public static func directNameserverPolicyDomains(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        bundle: Bundle = .main
    ) -> [String] {
        let patterns = selfBypassDomains(environment: environment, bundle: bundle).map { "+.\($0)" }
        return deduplicatedPreservingOrder(patterns)
    }

    // MARK: - Internal Helpers

    public static func normalizedHTTPURL(from raw: String) -> URL? {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("$(") else { return nil }
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              let host = url.host,
              !host.isEmpty else {
            return nil
        }
        return url
    }

    private static func resolveHTTPURL(
        envKey: String,
        plistKey: String,
        environment: [String: String],
        bundle: Bundle
    ) -> URL? {
        if let envValue = environment[envKey],
           let url = normalizedHTTPURL(from: envValue) {
            return url
        }
        if let plistValue = bundle.object(forInfoDictionaryKey: plistKey) as? String,
           let url = normalizedHTTPURL(from: plistValue) {
            return url
        }
        return nil
    }

    private static func parseDomainList(_ raw: String) -> [String] {
        guard !raw.contains("$(") else { return [] }
        let separators = CharacterSet(charactersIn: ",; \t\r\n")
        let tokens = raw.components(separatedBy: separators)
            .compactMap { normalizedDomainHost($0) }
        return deduplicatedPreservingOrder(tokens)
    }

    private static func normalizedDomainHost(_ raw: String?) -> String? {
        guard var host = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !host.isEmpty else {
            return nil
        }
        while host.hasPrefix("*.") {
            host.removeFirst(2)
        }
        while host.hasPrefix("+.") {
            host.removeFirst(2)
        }
        while host.hasPrefix(".") {
            host.removeFirst()
        }
        while host.hasSuffix(".") {
            host.removeLast()
        }
        guard !host.isEmpty,
              host != "localhost",
              !isIPAddressLiteral(host) else {
            return nil
        }
        return host
    }

    private static func isIPAddressLiteral(_ value: String) -> Bool {
        var ipv4 = in_addr()
        if value.withCString({ inet_pton(AF_INET, $0, &ipv4) }) == 1 {
            return true
        }
        var ipv6 = in6_addr()
        if value.withCString({ inet_pton(AF_INET6, $0, &ipv6) }) == 1 {
            return true
        }
        return false
    }

    private static func deduplicatedPreservingOrder(_ items: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        result.reserveCapacity(items.count)
        for item in items where seen.insert(item).inserted {
            result.append(item)
        }
        return result
    }
}
