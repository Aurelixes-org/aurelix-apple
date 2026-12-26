import Darwin
import Foundation

public enum CustomRuleMatchType: String, Codable, CaseIterable, Sendable, Identifiable {
    case domainSuffix = "DOMAIN-SUFFIX"
    case domain = "DOMAIN"
    case domainKeyword = "DOMAIN-KEYWORD"
    case ipCIDR = "IP-CIDR"
    case ipCIDR6 = "IP-CIDR6"

    public var id: String { rawValue }

    public var isIPRule: Bool {
        self == .ipCIDR || self == .ipCIDR6
    }
}

public enum CustomRuleAction: String, Codable, CaseIterable, Sendable, Identifiable {
    case direct = "DIRECT"
    case proxy = "PROXY"
    case reject = "REJECT"

    public var id: String { rawValue }
}

public struct CustomRule: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public var matchType: CustomRuleMatchType
    public var value: String
    public var action: CustomRuleAction
    public var isEnabled: Bool
    public let createdAt: Date

    public init(
        id: UUID = UUID(),
        matchType: CustomRuleMatchType,
        value: String,
        action: CustomRuleAction,
        isEnabled: Bool = true,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.matchType = matchType
        self.value = value
        self.action = action
        self.isEnabled = isEnabled
        self.createdAt = createdAt
    }

    /// Renders a Mihomo rule string (e.g. `DOMAIN-SUFFIX,example.com,PROXY` or `IP-CIDR,1.2.3.4/32,DIRECT,no-resolve`).
    public func renderMihomoRule(proxyTarget: String) -> String {
        let resolvedTarget: String
        switch action {
        case .direct:
            resolvedTarget = "DIRECT"
        case .proxy:
            resolvedTarget = proxyTarget.isEmpty ? "PROXY" : proxyTarget
        case .reject:
            resolvedTarget = "REJECT"
        }

        if matchType.isIPRule {
            return "\(matchType.rawValue),\(value),\(resolvedTarget),no-resolve"
        }
        return "\(matchType.rawValue),\(value),\(resolvedTarget)"
    }

    /// Returns true if an active Mihomo connection matches this rule, used to close
    /// existing connections so newly added/updated rules take effect immediately.
    public func matchesConnection(_ connection: MihomoConnection) -> Bool {
        switch matchType {
        case .domain:
            guard let host = connection.metadata.host?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
                  !host.isEmpty else {
                return false
            }
            return host == value.lowercased()

        case .domainSuffix:
            guard let host = connection.metadata.host?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
                  !host.isEmpty else {
                return false
            }
            let target = value.lowercased()
            return host == target || host.hasSuffix(".\(target)")

        case .domainKeyword:
            guard let host = connection.metadata.host?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
                  !host.isEmpty else {
                return false
            }
            return host.contains(value.lowercased())

        case .ipCIDR:
            guard let destIP = connection.metadata.destinationIP?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !destIP.isEmpty else {
                return false
            }
            return CustomRuleInputParser.ipv4(destIP, isInCIDR: value)

        case .ipCIDR6:
            guard let destIP = connection.metadata.destinationIP?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !destIP.isEmpty else {
                return false
            }
            return CustomRuleInputParser.ipv6(destIP, isInCIDR: value)
        }
    }
}

public enum CustomRuleValidationError: Error, Sendable, Equatable {
    case empty
    case invalidSyntax
}

public struct ParsedCustomRuleInput: Sendable, Equatable {
    public let matchType: CustomRuleMatchType
    public let value: String

    public init(matchType: CustomRuleMatchType, value: String) {
        self.matchType = matchType
        self.value = value
    }
}

public enum CustomRuleInputParser {
    /// Parses a user-supplied domain, URL, IPv4/IPv6 address, or CIDR into a normalized
    /// `(matchType, value)` pair. When `preferredMatchType` is `nil`, automatically infers
    /// IPv4/IPv6 CIDR vs `DOMAIN-SUFFIX`.
    public static func parse(
        rawInput: String,
        preferredMatchType: CustomRuleMatchType? = nil
    ) -> Result<ParsedCustomRuleInput, CustomRuleValidationError> {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .failure(.empty)
        }
        guard !trimmed.contains(","),
              !trimmed.contains("\n"),
              !trimmed.contains("\r"),
              !trimmed.contains("\"") else {
            return .failure(.invalidSyntax)
        }

        if preferredMatchType == .domainKeyword {
            let keyword = trimmed.lowercased()
            guard !keyword.contains(where: { $0.isWhitespace }) else {
                return .failure(.invalidSyntax)
            }
            return .success(ParsedCustomRuleInput(matchType: .domainKeyword, value: keyword))
        }

        let cleaned = stripURLWrapper(from: trimmed)
        guard !cleaned.isEmpty else {
            return .failure(.invalidSyntax)
        }

        // Check IPv4 / IPv4 CIDR
        if let normalizedV4 = normalizeIPv4OrCIDR(cleaned) {
            if let preferred = preferredMatchType, preferred != .ipCIDR {
                return .failure(.invalidSyntax)
            }
            return .success(ParsedCustomRuleInput(matchType: .ipCIDR, value: normalizedV4))
        }

        // Check IPv6 / IPv6 CIDR
        if let normalizedV6 = normalizeIPv6OrCIDR(cleaned) {
            if let preferred = preferredMatchType, preferred != .ipCIDR6 {
                return .failure(.invalidSyntax)
            }
            return .success(ParsedCustomRuleInput(matchType: .ipCIDR6, value: normalizedV6))
        }

        // If user explicitly forced IP rule type but input wasn't valid IP/CIDR
        if let preferred = preferredMatchType, preferred.isIPRule {
            return .failure(.invalidSyntax)
        }

        // Domain validation
        var domain = cleaned.lowercased()
        while domain.hasPrefix("*.") {
            domain = String(domain.dropFirst(2))
        }
        while domain.hasPrefix(".") {
            domain = String(domain.dropFirst())
        }
        while domain.hasSuffix(".") {
            domain = String(domain.dropLast())
        }

        guard isValidDomain(domain) else {
            return .failure(.invalidSyntax)
        }

        let resolvedType: CustomRuleMatchType = preferredMatchType ?? .domainSuffix
        return .success(ParsedCustomRuleInput(matchType: resolvedType, value: domain))
    }

    // MARK: - Normalization & Validation Helpers

    private static func stripURLWrapper(from input: String) -> String {
        var value = input

        // Strip scheme (e.g. https:// or http://)
        if let schemeRange = value.range(of: "://") {
            value = String(value[schemeRange.upperBound...])
        }

        // Preserve CIDR suffix like 10.0.0.0/8 or 2001:db8::/32 before stripping URL paths.
        if !looksLikeCIDR(value) {
            if let slashIdx = value.firstIndex(of: "/") {
                value = String(value[..<slashIdx])
            }
            if let queryIdx = value.firstIndex(of: "?") {
                value = String(value[..<queryIdx])
            }
            if let hashIdx = value.firstIndex(of: "#") {
                value = String(value[..<hashIdx])
            }
        }

        // Strip bracketed IPv6 with optional port: [2001:db8::1]:443 -> 2001:db8::1
        if value.hasPrefix("["), let closeBracket = value.firstIndex(of: "]") {
            let inner = String(value[value.index(after: value.startIndex)..<closeBracket])
            return inner
        }

        // Strip host:port for IPv4 or domain (exactly one colon)
        let colonCount = value.filter { $0 == ":" }.count
        if colonCount == 1, let colonIdx = value.firstIndex(of: ":") {
            let portPart = value[value.index(after: colonIdx)...]
            if !portPart.isEmpty, portPart.allSatisfy(\.isNumber) {
                value = String(value[..<colonIdx])
            }
        }

        return value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func looksLikeCIDR(_ value: String) -> Bool {
        let parts = value.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2,
              let prefix = Int(parts[1]),
              prefix >= 0, prefix <= 128 else {
            return false
        }
        let host = String(parts[0])
        return isValidIPv4(host) || isValidIPv6(host)
    }

    private static func normalizeIPv4OrCIDR(_ input: String) -> String? {
        let parts = input.split(separator: "/", omittingEmptySubsequences: false)
        if parts.count == 1 {
            guard isValidIPv4(input) else { return nil }
            return "\(input)/32"
        }
        if parts.count == 2 {
            let ip = String(parts[0])
            guard isValidIPv4(ip),
                  let prefix = Int(parts[1]),
                  (0...32).contains(prefix) else {
                return nil
            }
            return "\(ip)/\(prefix)"
        }
        return nil
    }

    private static func normalizeIPv6OrCIDR(_ input: String) -> String? {
        let parts = input.split(separator: "/", omittingEmptySubsequences: false)
        if parts.count == 1 {
            guard isValidIPv6(input) else { return nil }
            return "\(input.lowercased())/128"
        }
        if parts.count == 2 {
            let ip = String(parts[0])
            guard isValidIPv6(ip),
                  let prefix = Int(parts[1]),
                  (0...128).contains(prefix) else {
                return nil
            }
            return "\(ip.lowercased())/\(prefix)"
        }
        return nil
    }

    public static func isValidIPv4(_ ip: String) -> Bool {
        var addr = in_addr()
        return ip.withCString { inet_pton(AF_INET, $0, &addr) == 1 }
    }

    public static func isValidIPv6(_ ip: String) -> Bool {
        var addr = in6_addr()
        return ip.withCString { inet_pton(AF_INET6, $0, &addr) == 1 }
    }

    private static func isValidDomain(_ domain: String) -> Bool {
        guard !domain.isEmpty, domain.count <= 253 else { return false }
        let labels = domain.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2 else { return false }
        // TLD cannot be all-numeric (prevents malformed IPv4 like "999.1.1.1" from matching as a domain).
        if let tld = labels.last, tld.allSatisfy(\.isNumber) {
            return false
        }
        for label in labels {
            guard !label.isEmpty, label.count <= 63 else { return false }
            guard !label.hasPrefix("-"), !label.hasSuffix("-") else { return false }
            for ch in label {
                let isASCIIAlphaNum = (ch >= "a" && ch <= "z") || (ch >= "0" && ch <= "9")
                if !isASCIIAlphaNum && ch != "-" && ch != "_" {
                    return false
                }
            }
        }
        return true
    }

    // MARK: - CIDR Matching

    public static func ipv4(_ ip: String, isInCIDR cidr: String) -> Bool {
        let parts = cidr.split(separator: "/")
        guard parts.count == 2,
              let prefix = Int(parts[1]),
              (0...32).contains(prefix) else {
            return ip == cidr
        }
        var targetAddr = in_addr()
        var networkAddr = in_addr()
        guard ip.withCString({ inet_pton(AF_INET, $0, &targetAddr) == 1 }),
              String(parts[0]).withCString({ inet_pton(AF_INET, $0, &networkAddr) == 1 }) else {
            return false
        }
        if prefix == 0 { return true }
        let mask: UInt32 = ~UInt32(0) << (32 - prefix)
        let targetVal = UInt32(bigEndian: targetAddr.s_addr)
        let networkVal = UInt32(bigEndian: networkAddr.s_addr)
        return (targetVal & mask) == (networkVal & mask)
    }

    public static func ipv6(_ ip: String, isInCIDR cidr: String) -> Bool {
        let parts = cidr.split(separator: "/")
        guard parts.count == 2,
              let prefix = Int(parts[1]),
              (0...128).contains(prefix) else {
            return ip.lowercased() == cidr.lowercased()
        }
        var targetAddr = in6_addr()
        var networkAddr = in6_addr()
        guard ip.withCString({ inet_pton(AF_INET6, $0, &targetAddr) == 1 }),
              String(parts[0]).withCString({ inet_pton(AF_INET6, $0, &networkAddr) == 1 }) else {
            return false
        }
        let targetBytes = withUnsafeBytes(of: &targetAddr) { Array($0) }
        let networkBytes = withUnsafeBytes(of: &networkAddr) { Array($0) }
        let fullBytes = prefix / 8
        let remainingBits = prefix % 8
        for i in 0..<fullBytes {
            if targetBytes[i] != networkBytes[i] { return false }
        }
        if remainingBits > 0 {
            let mask = UInt8(0xFF) << (8 - remainingBits)
            if (targetBytes[fullBytes] & mask) != (networkBytes[fullBytes] & mask) {
                return false
            }
        }
        return true
    }
}
