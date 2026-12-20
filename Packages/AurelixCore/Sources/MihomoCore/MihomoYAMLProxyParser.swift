import AurelixShared
import Foundation

/// Lightweight, dependency-free parser that extracts `proxies:` and `proxy-groups:`
/// from a Mihomo YAML subscription so the UI can display and pre-select nodes
/// before the Mihomo kernel is started.
public enum MihomoYAMLProxyParser {
    public struct ParsedProxyEndpoint: Sendable, Equatable {
        public let name: String
        public let type: String
        public let server: String
        public let port: UInt16

        public init(name: String, type: String, server: String, port: UInt16) {
            self.name = name
            self.type = type
            self.server = server
            self.port = port
        }

        public var isQUICBased: Bool {
            let lower = type.lowercased()
            return lower == "hysteria2" || lower == "hy2" || lower == "hysteria" || lower == "tuic"
        }
    }

    public struct ParsedProxies: Sendable, Equatable {
        public let groups: [MihomoProxyNode]
        public let nodesByName: [String: MihomoProxyNode]
        public let endpointsByName: [String: ParsedProxyEndpoint]

        public init(
            groups: [MihomoProxyNode],
            nodesByName: [String: MihomoProxyNode],
            endpointsByName: [String: ParsedProxyEndpoint] = [:]
        ) {
            self.groups = groups
            self.nodesByName = nodesByName
            self.endpointsByName = endpointsByName
        }
    }

    public static func parse(yaml: String) -> ParsedProxies {
        let lines = yaml.components(separatedBy: .newlines)

        let (rawProxies, endpointsByName) = parseProxiesSection(lines: lines)
        let rawGroups = parseProxyGroupsSection(lines: lines)

        var nodesByName: [String: MihomoProxyNode] = [:]
        for proxy in rawProxies {
            nodesByName[proxy.name] = proxy
        }
        // Built-in virtual nodes
        nodesByName["DIRECT"] = MihomoProxyNode(name: "DIRECT", type: "Direct", now: nil, all: nil, alive: true, history: nil)
        nodesByName["REJECT"] = MihomoProxyNode(name: "REJECT", type: "Reject", now: nil, all: nil, alive: true, history: nil)

        var groups: [MihomoProxyNode] = []
        for group in rawGroups {
            nodesByName[group.name] = group
            groups.append(group)
        }

        // Fallback: if YAML has `proxies:` but no `proxy-groups:`, synthesize a default PROXY group
        if groups.isEmpty && !rawProxies.isEmpty {
            let names = rawProxies.map(\.name)
            let synth = MihomoProxyNode(
                name: "PROXY",
                type: "Selector",
                now: names.first,
                all: names,
                alive: true,
                history: nil
            )
            nodesByName[synth.name] = synth
            groups.append(synth)
        }

        return ParsedProxies(groups: groups, nodesByName: nodesByName, endpointsByName: endpointsByName)
    }

    // MARK: - Section Extractors

    private static func sectionLines(named sectionName: String, in lines: [String]) -> [String] {
        var result: [String] = []
        var inside = false

        for line in lines {
            if !line.isEmpty,
               let first = line.first,
               first != " ", first != "\t", first != "#", first != "-" {
                if let colonIdx = line.firstIndex(of: ":") {
                    let key = line[..<colonIdx].trimmingCharacters(in: .whitespaces)
                    if key == sectionName {
                        inside = true
                        continue
                    } else if inside {
                        break
                    }
                }
            } else if inside {
                result.append(line)
            }
        }
        return result
    }

    private static func parseProxiesSection(
        lines: [String]
    ) -> ([MihomoProxyNode], [String: ParsedProxyEndpoint]) {
        let sec = sectionLines(named: "proxies", in: lines)
        guard !sec.isEmpty else { return ([], [:]) }

        var results: [MihomoProxyNode] = []
        var endpoints: [String: ParsedProxyEndpoint] = [:]
        var currentName: String?
        var currentType: String?
        var currentServer: String?
        var currentPort: UInt16?
        var itemIndent: Int?

        func parsePort(_ raw: String) -> UInt16? {
            let clean = unquote(raw)
            if let num = UInt16(clean), num > 0 {
                return num
            }
            // Support Hysteria2 port-hopping syntax like "20000-30000" -> take first port
            if let firstPart = clean.split(separator: "-").first,
               let num = UInt16(firstPart), num > 0 {
                return num
            }
            return nil
        }

        func flushCurrent() {
            if let name = currentName, !name.isEmpty {
                let resolvedType = currentType ?? "Proxy"
                results.append(
                    MihomoProxyNode(
                        name: name,
                        type: resolvedType,
                        now: nil,
                        all: nil,
                        alive: nil,
                        history: nil
                    )
                )
                if let server = currentServer, !server.isEmpty, let port = currentPort {
                    endpoints[name] = ParsedProxyEndpoint(
                        name: name,
                        type: resolvedType,
                        server: server,
                        port: port
                    )
                }
            }
            currentName = nil
            currentType = nil
            currentServer = nil
            currentPort = nil
            itemIndent = nil
        }

        for rawLine in sec {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }
            let indent = rawLine.prefix(while: { $0 == " " || $0 == "\t" }).count

            // Flow-style item: `- { name: "HK 01", type: vless, server: ..., port: 443 }`
            if trimmed.hasPrefix("- {") || trimmed.hasPrefix("-{") {
                flushCurrent()
                if let name = extractFlowField("name", from: trimmed) {
                    let type = extractFlowField("type", from: trimmed) ?? "Proxy"
                    results.append(
                        MihomoProxyNode(name: name, type: type, now: nil, all: nil, alive: nil, history: nil)
                    )
                    if let server = extractFlowField("server", from: trimmed),
                       !server.isEmpty,
                       let portRaw = extractFlowField("port", from: trimmed),
                       let port = parsePort(portRaw) {
                        endpoints[name] = ParsedProxyEndpoint(
                            name: name,
                            type: type,
                            server: server,
                            port: port
                        )
                    }
                }
                continue
            }

            // Block-style item start: `- name: HK 01` or `- type: vless`
            if trimmed.hasPrefix("- ") {
                flushCurrent()
                itemIndent = indent
                let rest = String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                if let (k, v) = splitKeyValue(rest) {
                    switch k {
                    case "name": currentName = unquote(v)
                    case "type": currentType = unquote(v)
                    case "server": currentServer = unquote(v)
                    case "port": currentPort = parsePort(v)
                    default: break
                    }
                }
                continue
            }

            // Continuation key-value inside a block-style proxy item (ignore deeply nested sub-blocks)
            let maxFieldIndent = (itemIndent ?? 0) + 4
            if indent <= maxFieldIndent, let (k, v) = splitKeyValue(trimmed) {
                switch k {
                case "name": currentName = unquote(v)
                case "type": currentType = unquote(v)
                case "server": currentServer = unquote(v)
                case "port": currentPort = parsePort(v)
                default: break
                }
            }
        }

        flushCurrent()
        return (results, endpoints)
    }

    private static func parseProxyGroupsSection(lines: [String]) -> [MihomoProxyNode] {
        let sec = sectionLines(named: "proxy-groups", in: lines)
        guard !sec.isEmpty else { return [] }

        var groups: [MihomoProxyNode] = []
        var currentName: String?
        var currentType: String?
        var currentMembers: [String] = []
        var inProxiesList = false
        var groupIndent: Int?

        func flushCurrent() {
            if let name = currentName, !name.isEmpty, !currentMembers.isEmpty {
                groups.append(
                    MihomoProxyNode(
                        name: name,
                        type: normalizeGroupType(currentType ?? "select"),
                        now: currentMembers.first,
                        all: currentMembers,
                        alive: true,
                        history: nil
                    )
                )
            }
            currentName = nil
            currentType = nil
            currentMembers = []
            inProxiesList = false
        }

        for rawLine in sec {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }
            let indent = rawLine.prefix(while: { $0 == " " }).count

            // Flow-style group: `- { name: PROXY, type: select, proxies: [A, B] }`
            if (groupIndent == nil || indent <= groupIndent!),
               (trimmed.hasPrefix("- {") || trimmed.hasPrefix("-{")) {
                flushCurrent()
                groupIndent = indent
                if let name = extractFlowField("name", from: trimmed) {
                    let type = extractFlowField("type", from: trimmed) ?? "select"
                    let members = extractFlowArray("proxies", from: trimmed)
                    if !members.isEmpty {
                        groups.append(
                            MihomoProxyNode(
                                name: name,
                                type: normalizeGroupType(type),
                                now: members.first,
                                all: members,
                                alive: true,
                                history: nil
                            )
                        )
                    }
                }
                continue
            }

            // New block-style group item
            if trimmed.hasPrefix("- ") {
                if groupIndent == nil || indent <= groupIndent! {
                    flushCurrent()
                    groupIndent = indent
                    let rest = String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                    if let (k, v) = splitKeyValue(rest) {
                        if k == "name" { currentName = unquote(v) }
                        if k == "type" { currentType = unquote(v) }
                    }
                    continue
                } else if inProxiesList {
                    let item = String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                    let cleaned = unquote(stripInlineComment(item))
                    if !cleaned.isEmpty {
                        currentMembers.append(cleaned)
                    }
                    continue
                }
            }

            if let (k, v) = splitKeyValue(trimmed) {
                if k == "proxies" {
                    let val = v.trimmingCharacters(in: .whitespaces)
                    if val.hasPrefix("[") && val.hasSuffix("]") {
                        currentMembers.append(contentsOf: parseInlineArray(val))
                        inProxiesList = false
                    } else {
                        inProxiesList = true
                    }
                } else {
                    inProxiesList = false
                    if k == "name" { currentName = unquote(v) }
                    if k == "type" { currentType = unquote(v) }
                }
            }
        }

        flushCurrent()
        return groups
    }

    // MARK: - String Utilities

    private static func normalizeGroupType(_ raw: String) -> String {
        switch raw.lowercased() {
        case "select": return "Selector"
        case "url-test": return "URLTest"
        case "fallback": return "Fallback"
        case "load-balance": return "LoadBalance"
        default: return raw
        }
    }

    private static func splitKeyValue(_ text: String) -> (String, String)? {
        guard let colon = text.firstIndex(of: ":") else { return nil }
        let key = text[..<colon].trimmingCharacters(in: .whitespaces)
        let rawVal = text[text.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        return (key, stripInlineComment(rawVal))
    }

    private static func stripInlineComment(_ value: String) -> String {
        var inSingle = false
        var inDouble = false
        var result = ""
        for ch in value {
            if ch == "'" && !inDouble { inSingle.toggle() }
            else if ch == "\"" && !inSingle { inDouble.toggle() }
            else if ch == "#" && !inSingle && !inDouble { break }
            result.append(ch)
        }
        return result.trimmingCharacters(in: .whitespaces)
    }

    private static func unquote(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        if trimmed.count >= 2 {
            if (trimmed.hasPrefix("\"") && trimmed.hasSuffix("\"")) ||
               (trimmed.hasPrefix("'") && trimmed.hasSuffix("'")) {
                return String(trimmed.dropFirst().dropLast())
            }
        }
        return trimmed
    }

    private static func extractFlowField(_ field: String, from line: String) -> String? {
        guard let openBrace = line.firstIndex(of: "{"),
              let closeBrace = line.lastIndex(of: "}") else { return nil }
        let inner = String(line[line.index(after: openBrace)..<closeBrace])
        let tokens = splitTopLevelCSV(inner)
        for token in tokens {
            if let (k, v) = splitKeyValue(token), k == field {
                let cleaned = unquote(v)
                return cleaned.isEmpty ? nil : cleaned
            }
        }
        return nil
    }

    private static func extractFlowArray(_ field: String, from line: String) -> [String] {
        guard let openBrace = line.firstIndex(of: "{"),
              let closeBrace = line.lastIndex(of: "}") else { return [] }
        let inner = String(line[line.index(after: openBrace)..<closeBrace])
        let tokens = splitTopLevelCSV(inner)
        for token in tokens {
            if let (k, v) = splitKeyValue(token), k == field {
                return parseInlineArray(v)
            }
        }
        return []
    }

    private static func parseInlineArray(_ value: String) -> [String] {
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("["), trimmed.hasSuffix("]") else { return [] }
        let inner = String(trimmed.dropFirst().dropLast())
        return splitTopLevelCSV(inner)
            .map { unquote($0) }
            .filter { !$0.isEmpty }
    }

    private static func splitTopLevelCSV(_ text: String) -> [String] {
        var parts: [String] = []
        var current = ""
        var inSingle = false
        var inDouble = false
        var bracketDepth = 0

        for ch in text {
            if ch == "'" && !inDouble { inSingle.toggle() }
            else if ch == "\"" && !inSingle { inDouble.toggle() }
            else if !inSingle && !inDouble {
                if ch == "[" || ch == "{" { bracketDepth += 1 }
                else if ch == "]" || ch == "}" { bracketDepth = max(0, bracketDepth - 1) }
                else if ch == "," && bracketDepth == 0 {
                    parts.append(current.trimmingCharacters(in: .whitespaces))
                    current = ""
                    continue
                }
            }
            current.append(ch)
        }
        let tail = current.trimmingCharacters(in: .whitespaces)
        if !tail.isEmpty {
            parts.append(tail)
        }
        return parts
    }
}
