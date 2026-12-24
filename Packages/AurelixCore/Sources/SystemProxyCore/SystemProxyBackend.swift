import AurelixShared
import Foundation
import SystemConfiguration

public protocol SystemProxyBackend: Sendable {
    func activeNetworkServices() throws -> [String]
    func readProxyState(for serviceName: String) throws -> NetworkServiceProxyState
    func applyProxyState(_ state: NetworkServiceProxyState) throws
    func readDNSServers(for serviceName: String) throws -> [String]
    func applyDNSServers(_ servers: [String], for serviceName: String) throws
    func flushDNSCache()
}

public extension SystemProxyBackend {
    func flushDNSCache() {}
}

public struct MacOSNetworkSetupBackend: SystemProxyBackend {
    private static let networksetupPath = "/usr/sbin/networksetup"

    public init() {}

    public func activeNetworkServices() throws -> [String] {
        if let scServices = Self.activeNetworkServicesFromSystemConfiguration(), !scServices.isEmpty {
            return scServices
        }

        var discovered: [String] = []

        if let primaryName = Self.primaryServiceNameFromSystemConfiguration() {
            discovered.append(primaryName)
        }

        let listed = try Self.listEnabledServicesViaNetworksetup()
        for name in listed where !discovered.contains(name) {
            if Self.isLikelyActiveService(name) {
                discovered.append(name)
            }
        }

        if discovered.isEmpty {
            discovered = listed
        }

        guard !discovered.isEmpty else {
            throw AurelixError.systemProxyFailed("No active macOS network services found.")
        }
        return discovered
    }

    public func readProxyState(for serviceName: String) throws -> NetworkServiceProxyState {
        if let fastState = Self.readProxyStateFromSystemConfiguration(for: serviceName) {
            return fastState
        }

        let httpRaw = try runNetworksetup(["-getwebproxy", serviceName])
        let httpsRaw = try runNetworksetup(["-getsecurewebproxy", serviceName])
        let socksRaw = try runNetworksetup(["-getsocksfirewallproxy", serviceName])
        let bypassRaw = try runNetworksetup(["-getproxybypassdomains", serviceName])

        return NetworkServiceProxyState(
            serviceName: serviceName,
            http: NetworkSetupOutputParser.parseProxyEndpoint(httpRaw),
            https: NetworkSetupOutputParser.parseProxyEndpoint(httpsRaw),
            socks: NetworkSetupOutputParser.parseProxyEndpoint(socksRaw),
            bypassDomains: NetworkSetupOutputParser.parseBypassDomains(bypassRaw)
        )
    }

    public func applyProxyState(_ state: NetworkServiceProxyState) throws {
        let service = state.serviceName
        var firstError: Error?

        func runBestEffort(_ args: [String]) {
            do {
                _ = try runNetworksetup(args)
            } catch {
                if firstError == nil { firstError = error }
            }
        }

        // HTTP proxy (`-setwebproxy` sets server, port, and turns the proxy on in a single call)
        if state.http.enabled && !state.http.host.isEmpty && state.http.port > 0 {
            runBestEffort(["-setwebproxy", service, state.http.host, "\(state.http.port)"])
        } else {
            runBestEffort(["-setwebproxystate", service, "off"])
        }

        // HTTPS proxy (`-setsecurewebproxy` sets server, port, and turns the proxy on in a single call)
        if state.https.enabled && !state.https.host.isEmpty && state.https.port > 0 {
            runBestEffort(["-setsecurewebproxy", service, state.https.host, "\(state.https.port)"])
        } else {
            runBestEffort(["-setsecurewebproxystate", service, "off"])
        }

        // SOCKS proxy (`-setsocksfirewallproxy` sets server, port, and turns the proxy on in a single call)
        if state.socks.enabled && !state.socks.host.isEmpty && state.socks.port > 0 {
            runBestEffort(["-setsocksfirewallproxy", service, state.socks.host, "\(state.socks.port)"])
        } else {
            runBestEffort(["-setsocksfirewallproxystate", service, "off"])
        }

        // Bypass domains
        if state.bypassDomains.isEmpty {
            runBestEffort(["-setproxybypassdomains", service, "Empty"])
        } else {
            runBestEffort(["-setproxybypassdomains", service] + state.bypassDomains)
        }

        if let firstError {
            throw firstError
        }
    }

    public func readDNSServers(for serviceName: String) throws -> [String] {
        if let fastDNS = Self.readDNSServersFromSystemConfiguration(for: serviceName) {
            return fastDNS
        }
        let raw = try runNetworksetup(["-getdnsservers", serviceName])
        return NetworkSetupOutputParser.parseDNSServers(raw)
    }

    public func applyDNSServers(_ servers: [String], for serviceName: String) throws {
        if servers.isEmpty {
            _ = try runNetworksetup(["-setdnsservers", serviceName, "Empty"])
        } else {
            _ = try runNetworksetup(["-setdnsservers", serviceName] + servers)
        }
    }

    public func flushDNSCache() {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/dscacheutil")
        proc.arguments = ["-flushcache"]
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        try? proc.run()
        proc.waitUntilExit()
    }

    // MARK: - Internals

    private static func currentSetServices(prefs: SCPreferences) -> [SCNetworkService] {
        if let currentSet = SCNetworkSetCopyCurrent(prefs),
           let setServices = SCNetworkSetCopyServices(currentSet) as? [SCNetworkService] {
            return setServices
        }
        return (SCNetworkServiceCopyAll(prefs) as? [SCNetworkService]) ?? []
    }

    private static func activeNetworkServicesFromSystemConfiguration() -> [String]? {
        guard let prefs = SCPreferencesCreate(nil, "link.aurelixes.macos.proxy" as CFString, nil),
              let store = SCDynamicStoreCreate(nil, "link.aurelixes.macos.proxy" as CFString, nil, nil) else {
            return nil
        }

        let services = currentSetServices(prefs: prefs)
        guard !services.isEmpty else { return nil }

        let primaryServiceID: String? = {
            if let ipv4 = SCDynamicStoreCopyValue(store, "State:/Network/Global/IPv4" as CFString) as? [String: Any],
               let id = ipv4["PrimaryService"] as? String {
                return id
            }
            if let ipv6 = SCDynamicStoreCopyValue(store, "State:/Network/Global/IPv6" as CFString) as? [String: Any],
               let id = ipv6["PrimaryService"] as? String {
                return id
            }
            return nil
        }()

        var activeWithLink: [String] = []
        var primaryName: String?
        var enabledLikely: [String] = []

        for service in services {
            guard SCNetworkServiceGetEnabled(service),
                  let serviceID = SCNetworkServiceGetServiceID(service) as String?,
                  let name = SCNetworkServiceGetName(service) as String?,
                  !name.isEmpty else {
                continue
            }

            // Skip virtual/VPN services that do not expose a standard Proxies protocol.
            guard SCNetworkServiceCopyProtocol(service, kSCNetworkProtocolTypeProxies) != nil else {
                continue
            }

            if serviceID == primaryServiceID {
                primaryName = name
            }

            let hasIPv4 = SCDynamicStoreCopyValue(store, "State:/Network/Service/\(serviceID)/IPv4" as CFString) != nil
            let hasIPv6 = SCDynamicStoreCopyValue(store, "State:/Network/Service/\(serviceID)/IPv6" as CFString) != nil
            if hasIPv4 || hasIPv6 {
                if !activeWithLink.contains(name) {
                    activeWithLink.append(name)
                }
            }

            if isLikelyActiveService(name), !enabledLikely.contains(name) {
                enabledLikely.append(name)
            }
        }

        var ordered: [String] = []
        if let primaryName {
            ordered.append(primaryName)
        }
        for name in activeWithLink where !ordered.contains(name) {
            ordered.append(name)
        }

        // If the Mac is currently offline (no active IPv4/IPv6 interface), fall back to
        // likely physical interfaces so connecting still prepares Wi-Fi/Ethernet.
        if ordered.isEmpty {
            ordered = enabledLikely
        }

        return ordered.isEmpty ? nil : ordered
    }

    private static func findNetworkService(named serviceName: String, in prefs: SCPreferences) -> SCNetworkService? {
        for service in currentSetServices(prefs: prefs) {
            if let name = SCNetworkServiceGetName(service) as String?, name == serviceName {
                return service
            }
        }
        if let allServices = SCNetworkServiceCopyAll(prefs) as? [SCNetworkService] {
            for service in allServices {
                if let name = SCNetworkServiceGetName(service) as String?, name == serviceName {
                    return service
                }
            }
        }
        return nil
    }

    private static func readProxyStateFromSystemConfiguration(for serviceName: String) -> NetworkServiceProxyState? {
        guard let prefs = SCPreferencesCreate(nil, "link.aurelixes.macos.proxy" as CFString, nil),
              let service = findNetworkService(named: serviceName, in: prefs),
              let proto = SCNetworkServiceCopyProtocol(service, kSCNetworkProtocolTypeProxies) else {
            return nil
        }

        let config = (SCNetworkProtocolGetConfiguration(proto) as? [String: Any]) ?? [:]

        func boolValue(_ key: CFString) -> Bool {
            if let num = config[key as String] as? NSNumber {
                return num.intValue != 0
            }
            if let flag = config[key as String] as? Bool {
                return flag
            }
            return false
        }

        func stringValue(_ key: CFString) -> String {
            (config[key as String] as? String) ?? ""
        }

        func intValue(_ key: CFString) -> Int {
            if let num = config[key as String] as? NSNumber {
                return num.intValue
            }
            if let str = config[key as String] as? String, let parsed = Int(str) {
                return parsed
            }
            return 0
        }

        let http = ProxyEndpointConfig(
            enabled: boolValue(kSCPropNetProxiesHTTPEnable),
            host: stringValue(kSCPropNetProxiesHTTPProxy),
            port: intValue(kSCPropNetProxiesHTTPPort)
        )
        let https = ProxyEndpointConfig(
            enabled: boolValue(kSCPropNetProxiesHTTPSEnable),
            host: stringValue(kSCPropNetProxiesHTTPSProxy),
            port: intValue(kSCPropNetProxiesHTTPSPort)
        )
        let socks = ProxyEndpointConfig(
            enabled: boolValue(kSCPropNetProxiesSOCKSEnable),
            host: stringValue(kSCPropNetProxiesSOCKSProxy),
            port: intValue(kSCPropNetProxiesSOCKSPort)
        )
        let bypass = (config[kSCPropNetProxiesExceptionsList as String] as? [String]) ?? []

        return NetworkServiceProxyState(
            serviceName: serviceName,
            http: http,
            https: https,
            socks: socks,
            bypassDomains: bypass
        )
    }

    private static func readDNSServersFromSystemConfiguration(for serviceName: String) -> [String]? {
        guard let prefs = SCPreferencesCreate(nil, "link.aurelixes.macos.proxy" as CFString, nil),
              let service = findNetworkService(named: serviceName, in: prefs),
              let proto = SCNetworkServiceCopyProtocol(service, kSCNetworkProtocolTypeDNS) else {
            return nil
        }

        let config = (SCNetworkProtocolGetConfiguration(proto) as? [String: Any]) ?? [:]
        return (config[kSCPropNetDNSServerAddresses as String] as? [String]) ?? []
    }

    private static func primaryServiceNameFromSystemConfiguration() -> String? {
        guard let store = SCDynamicStoreCreate(nil, "link.aurelixes.macos.proxy" as CFString, nil, nil),
              let ipv4 = SCDynamicStoreCopyValue(store, "State:/Network/Global/IPv4" as CFString) as? [String: Any],
              let primaryServiceID = ipv4["PrimaryService"] as? String,
              let prefs = SCPreferencesCreate(nil, "link.aurelixes.macos.proxy" as CFString, nil),
              let services = SCNetworkServiceCopyAll(prefs) as? [SCNetworkService] else {
            return nil
        }

        for service in services {
            if let serviceID = SCNetworkServiceGetServiceID(service) as String?,
               serviceID == primaryServiceID,
               let name = SCNetworkServiceGetName(service) as String? {
                return name
            }
        }
        return nil
    }

    private static func listEnabledServicesViaNetworksetup() throws -> [String] {
        let output = try runNetworksetupStatic(["-listallnetworkservices"])
        return output
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { line in
                !line.isEmpty
                    && !line.hasPrefix("An asterisk")
                    && !line.hasPrefix("*")
            }
    }

    private static func isLikelyActiveService(_ name: String) -> Bool {
        let lower = name.lowercased()
        return lower.contains("wi-fi")
            || lower.contains("wifi")
            || lower.contains("ethernet")
            || lower.contains("lan")
            || lower.contains("thunderbolt")
            || lower.contains("usb")
    }

    private func runNetworksetup(_ arguments: [String]) throws -> String {
        try Self.runNetworksetupStatic(arguments)
    }

    private static func runNetworksetupStatic(_ arguments: [String]) throws -> String {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: networksetupPath)
        proc.arguments = arguments

        let stdout = Pipe()
        let stderr = Pipe()
        proc.standardOutput = stdout
        proc.standardError = stderr

        do {
            try proc.run()
        } catch {
            throw AurelixError.systemProxyFailed("Failed to execute networksetup: \(error.localizedDescription)")
        }

        proc.waitUntilExit()
        let outData = stdout.fileHandleForReading.readDataToEndOfFile()
        let errData = stderr.fileHandleForReading.readDataToEndOfFile()
        let outText = String(data: outData, encoding: .utf8) ?? ""
        let errText = String(data: errData, encoding: .utf8) ?? ""

        guard proc.terminationStatus == 0 else {
            let detail = errText.isEmpty ? outText : errText
            throw AurelixError.systemProxyFailed(
                "networksetup \(arguments.joined(separator: " ")) failed (\(proc.terminationStatus)): \(detail.trimmingCharacters(in: .whitespacesAndNewlines))"
            )
        }
        return outText
    }
}

public enum NetworkSetupOutputParser {
    public static func parseProxyEndpoint(_ output: String) -> ProxyEndpointConfig {
        var enabled = false
        var host = ""
        var port = 0

        for line in output.components(separatedBy: .newlines) {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            switch key {
            case "enabled":
                enabled = value.lowercased() == "yes"
            case "server":
                host = value
            case "port":
                port = Int(value) ?? 0
            default:
                break
            }
        }
        return ProxyEndpointConfig(enabled: enabled, host: host, port: port)
    }

    public static func parseBypassDomains(_ output: String) -> [String] {
        let lines = output
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        if lines.count == 1 && lines[0].lowercased().contains("aren't any bypass domains") {
            return []
        }
        return lines
    }

    public static func parseDNSServers(_ output: String) -> [String] {
        let lines = output
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        if lines.count == 1 && lines[0].lowercased().contains("aren't any dns servers") {
            return []
        }
        return lines
    }
}
