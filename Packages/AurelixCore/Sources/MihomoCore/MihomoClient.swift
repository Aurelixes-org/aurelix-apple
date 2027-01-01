import AurelixShared
import Foundation

public struct MihomoConfigPatch: Encodable, Sendable {
    public var mode: ProxyMode?
    public var allowLan: Bool?
    public var mixedPort: Int?
    public var logLevel: String?
    public var tun: TunPatch?

    public struct TunPatch: Encodable, Sendable {
        public let enable: Bool
        public init(enable: Bool) {
            self.enable = enable
        }
    }

    enum CodingKeys: String, CodingKey {
        case mode
        case allowLan = "allow-lan"
        case mixedPort = "mixed-port"
        case logLevel = "log-level"
        case tun
    }

    public init(
        mode: ProxyMode? = nil,
        allowLan: Bool? = nil,
        mixedPort: Int? = nil,
        logLevel: String? = nil,
        tun: TunPatch? = nil
    ) {
        self.mode = mode
        self.allowLan = allowLan
        self.mixedPort = mixedPort
        self.logLevel = logLevel
        self.tun = tun
    }
}

public actor MihomoClient {
    public let socketPath: String
    private let http: UDSHTTPTransport
    private let ws: UDSWebSocketClient
    private let decoder = JSONDecoder()
    private let encoder = JSONEncoder()

    public init(socketPath: String) {
        self.socketPath = socketPath
        self.http = UDSHTTPTransport(socketPath: socketPath)
        self.ws = UDSWebSocketClient(socketPath: socketPath)
    }

    // MARK: - REST Endpoints

    public func getVersion(
        timeout: TimeInterval = AppDefaults.Timing.mihomoUDSRequestTimeoutSeconds
    ) async throws -> MihomoVersion {
        let response = try await sendJSONRequest(method: "GET", path: "/version", timeout: timeout)
        return try decode(MihomoVersion.self, from: response.body)
    }

    public func getConfigs() async throws -> MihomoConfigs {
        let response = try await sendJSONRequest(method: "GET", path: "/configs")
        return try decode(MihomoConfigs.self, from: response.body)
    }

    public func reloadConfig(path configPath: String, force: Bool = true) async throws {
        struct ReloadBody: Encodable {
            let path: String
        }
        let body = try encoder.encode(ReloadBody(path: configPath))
        let query = force ? "?force=true" : ""
        _ = try await sendJSONRequest(method: "PUT", path: "/configs\(query)", body: body)
    }

    public func patchConfigs(_ patch: MihomoConfigPatch) async throws {
        let body = try encoder.encode(patch)
        _ = try await sendJSONRequest(method: "PATCH", path: "/configs", body: body)
    }

    public func getProxies() async throws -> MihomoProxiesResponse {
        let response = try await sendJSONRequest(method: "GET", path: "/proxies")
        return try decode(MihomoProxiesResponse.self, from: response.body)
    }

    public func selectProxy(group: String, proxy: String) async throws {
        struct SelectBody: Encodable {
            let name: String
        }
        let encodedGroup = Self.encodePathSegment(group)
        let body = try encoder.encode(SelectBody(name: proxy))
        _ = try await sendJSONRequest(method: "PUT", path: "/proxies/\(encodedGroup)", body: body)
    }

    public func testProxyDelay(
        name: String,
        url: String = AppDefaults.Network.connectivityCheckURL,
        timeoutMs: Int = AppDefaults.Timing.proxyDelayTimeoutMs
    ) async throws -> Int {
        let encodedName = Self.encodePathSegment(name)
        let encodedURL = Self.encodeQueryValue(url)
        let path = "/proxies/\(encodedName)/delay?url=\(encodedURL)&timeout=\(timeoutMs)"
        let response = try await sendJSONRequest(
            method: "GET",
            path: path,
            timeout: TimeInterval(timeoutMs) / 1000.0 + 5.0
        )
        let result = try decode(MihomoDelayResult.self, from: response.body)
        return result.delay
    }

    public func testGroupDelay(
        group: String,
        url: String = AppDefaults.Network.connectivityCheckURL,
        timeoutMs: Int = AppDefaults.Timing.proxyDelayTimeoutMs
    ) async throws -> [String: Int] {
        let encodedGroup = Self.encodePathSegment(group)
        let encodedURL = Self.encodeQueryValue(url)
        let path = "/group/\(encodedGroup)/delay?url=\(encodedURL)&timeout=\(timeoutMs)"
        let response = try await sendJSONRequest(
            method: "GET",
            path: path,
            timeout: TimeInterval(timeoutMs) / 1000.0 + 10.0
        )
        return try decode([String: Int].self, from: response.body)
    }

    public func closeAllConnections() async throws {
        _ = try await sendJSONRequest(method: "DELETE", path: "/connections")
    }

    public func closeConnection(id: String) async throws {
        let encodedID = Self.encodePathSegment(id)
        _ = try await sendJSONRequest(method: "DELETE", path: "/connections/\(encodedID)")
    }

    // MARK: - WebSocket Streams

    public nonisolated func streamTraffic() -> AsyncThrowingStream<MihomoTrafficSample, Error> {
        decodeStream(path: "/traffic", as: MihomoTrafficSample.self)
    }

    public nonisolated func streamConnections() -> AsyncThrowingStream<MihomoConnectionsSnapshot, Error> {
        decodeStream(path: "/connections", as: MihomoConnectionsSnapshot.self)
    }

    public nonisolated func streamLogs(level: String = AppDefaults.Network.defaultLogLevel) -> AsyncThrowingStream<MihomoLogEntry, Error> {
        let encodedLevel = Self.encodeQueryValue(level)
        return decodeStream(path: "/logs?level=\(encodedLevel)", as: MihomoLogEntry.self)
    }

    // MARK: - Internals

    private nonisolated func decodeStream<T: Decodable & Sendable>(
        path: String,
        as type: T.Type
    ) -> AsyncThrowingStream<T, Error> {
        let rawStream = ws.streamTextMessages(path: path)
        return AsyncThrowingStream { continuation in
            let task = Task {
                let localDecoder = JSONDecoder()
                do {
                    for try await data in rawStream {
                        let decoded = try localDecoder.decode(T.self, from: data)
                        continuation.yield(decoded)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    private func sendJSONRequest(
        method: String,
        path: String,
        body: Data? = nil,
        timeout: TimeInterval = AppDefaults.Timing.mihomoUDSRequestTimeoutSeconds
    ) async throws -> UDSHTTPResponse {
        let response = try await http.send(
            method: method,
            path: path,
            body: body,
            contentType: body != nil ? "application/json" : nil,
            timeout: timeout
        )
        guard (200..<300).contains(response.statusCode) else {
            let bodyText = String(data: response.body, encoding: .utf8) ?? "<binary>"
            throw AurelixError.udsHTTPFailed(statusCode: response.statusCode, body: bodyText)
        }
        return response
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do {
            return try decoder.decode(type, from: data)
        } catch {
            let snippet = String(data: data.prefix(256), encoding: .utf8) ?? "<binary>"
            throw AurelixError.udsDecodingFailed("\(error.localizedDescription) (payload: \(snippet))")
        }
    }

    public nonisolated static func encodePathSegment(_ value: String) -> String {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/?&=#+%")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    public nonisolated static func encodeQueryValue(_ value: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=?+#/%")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}
