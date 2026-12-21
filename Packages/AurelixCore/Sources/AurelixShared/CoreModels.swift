import Foundation

public enum ProxyMode: String, Codable, CaseIterable, Sendable, Identifiable {
    case rule
    case global
    case direct

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .rule: return "Rule"
        case .global: return "Global"
        case .direct: return "Direct"
        }
    }
}

public enum KernelExecutionMode: String, Codable, Sendable, Equatable {
    case user
    case privileged
}

public enum CoreLifecycleState: Sendable, Equatable {
    case stopped
    case starting
    case running(mode: KernelExecutionMode, version: String)
    case reloading
    case stopping
    case failed(String)

    public var isRunning: Bool {
        if case .running = self { return true }
        return false
    }

    public var statusText: String {
        switch self {
        case .stopped: return "Stopped"
        case .starting: return "Starting…"
        case .running(let mode, let version):
            return "Running (\(mode.rawValue), \(version))"
        case .reloading: return "Reloading…"
        case .stopping: return "Stopping…"
        case .failed(let message): return "Failed: \(message)"
        }
    }
}

public enum AurelixError: LocalizedError, Sendable {
    case mihomoBinaryNotFound
    case invalidYAML(String)
    case kernelStartFailed(String)
    case kernelNotReady
    case udsConnectionFailed(String)
    case udsHTTPFailed(statusCode: Int, body: String)
    case udsDecodingFailed(String)
    case systemProxyFailed(String)
    case invalidURL(String)

    public var errorDescription: String? {
        switch self {
        case .mihomoBinaryNotFound:
            return "Mihomo binary not found. Run Scripts/fetch-mihomo.sh or check Contents/Helpers/aurelix-core."
        case .invalidYAML(let reason):
            return "Invalid Mihomo YAML configuration: \(reason)"
        case .kernelStartFailed(let reason):
            return "Failed to start Mihomo kernel: \(reason)"
        case .kernelNotReady:
            return "Mihomo control socket did not become ready in time."
        case .udsConnectionFailed(let reason):
            return "Unix socket connection failed: \(reason)"
        case .udsHTTPFailed(let statusCode, let body):
            return "Mihomo API returned HTTP \(statusCode): \(body)"
        case .udsDecodingFailed(let reason):
            return "Failed to decode Mihomo response: \(reason)"
        case .systemProxyFailed(let reason):
            return "System proxy error: \(reason)"
        case .invalidURL(let url):
            return "Invalid URL: \(url)"
        }
    }
}

// MARK: - Mihomo API Models

public struct MihomoVersion: Codable, Sendable, Equatable {
    public let version: String
    public let meta: Bool?

    public init(version: String, meta: Bool? = nil) {
        self.version = version
        self.meta = meta
    }
}

public struct MihomoConfigs: Codable, Sendable, Equatable {
    public let mixedPort: Int?
    public let port: Int?
    public let socksPort: Int?
    public let allowLan: Bool?
    public let mode: String?
    public let logLevel: String?

    enum CodingKeys: String, CodingKey {
        case mixedPort = "mixed-port"
        case port
        case socksPort = "socks-port"
        case allowLan = "allow-lan"
        case mode
        case logLevel = "log-level"
    }
}

public struct MihomoDelayHistoryEntry: Codable, Sendable, Equatable {
    public let time: String?
    public let delay: Int
}

public struct MihomoProxyNode: Codable, Sendable, Equatable, Identifiable {
    public var id: String { name }
    public let name: String
    public let type: String
    public let now: String?
    public let all: [String]?
    public let alive: Bool?
    public let history: [MihomoDelayHistoryEntry]?

    public init(
        name: String,
        type: String,
        now: String? = nil,
        all: [String]? = nil,
        alive: Bool? = nil,
        history: [MihomoDelayHistoryEntry]? = nil
    ) {
        self.name = name
        self.type = type
        self.now = now
        self.all = all
        self.alive = alive
        self.history = history
    }

    public var isGroup: Bool {
        all != nil && !(all?.isEmpty ?? true)
    }

    public var latestDelay: Int? {
        history?.last?.delay
    }
}

public struct MihomoProxiesResponse: Codable, Sendable, Equatable {
    public let proxies: [String: MihomoProxyNode]
}

public struct MihomoDelayResult: Codable, Sendable, Equatable {
    public let delay: Int
}

public struct MihomoTrafficSample: Codable, Sendable, Equatable {
    public let up: Int64
    public let down: Int64

    public init(up: Int64 = 0, down: Int64 = 0) {
        self.up = up
        self.down = down
    }
}

public struct MihomoConnectionMetadata: Codable, Sendable, Equatable {
    public let network: String?
    public let type: String?
    public let sourceIP: String?
    public let destinationIP: String?
    public let sourcePort: String?
    public let destinationPort: String?
    public let host: String?
    public let processPath: String?
}

public struct MihomoConnection: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let metadata: MihomoConnectionMetadata
    public let upload: Int64
    public let download: Int64
    public let start: String
    public let chains: [String]
    public let rule: String
    public let rulePayload: String?
}

public struct MihomoConnectionsSnapshot: Codable, Sendable, Equatable {
    public let downloadTotal: Int64
    public let uploadTotal: Int64
    public let connections: [MihomoConnection]?
}

public struct MihomoLogEntry: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let timestamp: Date
    public let type: String
    public let payload: String

    enum CodingKeys: String, CodingKey {
        case type
        case payload
    }

    public init(id: UUID = UUID(), timestamp: Date = Date(), type: String, payload: String) {
        self.id = id
        self.timestamp = timestamp
        self.type = type
        self.payload = payload
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = UUID()
        self.timestamp = Date()
        self.type = try container.decode(String.self, forKey: .type)
        self.payload = try container.decode(String.self, forKey: .payload)
    }
}

public enum ByteRateFormatter {
    public static func formatRate(_ bytesPerSecond: Int64) -> String {
        let value = Double(max(0, bytesPerSecond))
        if value < 1024 {
            return String(format: "%.0f B/s", value)
        } else if value < 1024 * 1024 {
            return String(format: "%.1f KB/s", value / 1024)
        } else if value < 1024 * 1024 * 1024 {
            return String(format: "%.2f MB/s", value / (1024 * 1024))
        } else {
            return String(format: "%.2f GB/s", value / (1024 * 1024 * 1024))
        }
    }

    /// Integer-only compact rate formatter for the macOS menu bar (e.g. `0 B/s`, `4 KB/s`, `12 MB/s`).
    public static func formatCompactIntegerRate(_ bytesPerSecond: Int64) -> String {
        let value = Double(max(0, bytesPerSecond))
        if value < 1024 {
            return "\(Int(value)) B/s"
        } else if value < 1024 * 1024 {
            return "\(Int((value / 1024).rounded())) KB/s"
        } else if value < 1024 * 1024 * 1024 {
            return "\(Int((value / (1024 * 1024)).rounded())) MB/s"
        } else {
            return "\(Int((value / (1024 * 1024 * 1024)).rounded())) GB/s"
        }
    }
}
