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

        // HTTP proxy
        if state.http.enabled && !state.http.host.isEmpty && state.http.port > 0 {
            runBestEffort(["-setwebproxy", service, state.http.host, "\(state.http.port)"])
            runBestEffort(["-setwebproxystate", service, "on"])
        } else {
            runBestEffort(["-setwebproxystate", service, "off"])
        }

        // HTTPS proxy
        if state.https.enabled && !state.https.host.isEmpty && state.https.port > 0 {
            runBestEffort(["-setsecurewebproxy", service, state.https.host, "\(state.https.port)"])
            runBestEffort(["-setsecurewebproxystate", service, "on"])
        } else {
            runBestEffort(["-setsecurewebproxystate", service, "off"])
        }

        // SOCKS proxy
        if state.socks.enabled && !state.socks.host.isEmpty && state.socks.port > 0 {
            runBestEffort(["-setsocksfirewallproxy", service, state.socks.host, "\(state.socks.port)"])
            runBestEffort(["-setsocksfirewallproxystate", service, "on"])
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
