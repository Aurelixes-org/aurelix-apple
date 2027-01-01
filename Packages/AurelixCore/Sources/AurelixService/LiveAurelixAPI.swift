import AurelixShared
import Foundation

/// Production Control API client aligned with `Contracts/client-schemas.json`
/// and `/v1/client/*` endpoints.
public struct LiveAurelixAPI: AurelixAPIProtocol, Sendable {
    public let baseURL: URL
    public let clientVersion: String
    public let contractVersion: String
    private let transport: HTTPTransport

    public init(
        baseURL: URL = AurelixContractConstants.defaultAPIBaseURL,
        clientVersion: String = HWIDProvider.defaultAppVersion(),
        contractVersion: String = AurelixContractConstants.contractVersion,
        transport: HTTPTransport = URLSessionHTTPTransport()
    ) {
        self.baseURL = baseURL
        self.clientVersion = clientVersion
        self.contractVersion = contractVersion
        self.transport = transport
    }

    public func loginWithPassword(
        email: String,
        password: String,
        device: DeviceMetadata
    ) async throws -> AuthTokens {
        let dto = ClientPasswordLoginRequestDTO(email: email, password: password, device: device)
        let response: ClientAuthTokensDTO = try await sendJSON(
            method: "POST",
            path: "/v1/client/auth/login",
            body: dto
        )
        return response.toDomain()
    }

    public func exchangeOAuthCode(
        code: String,
        codeVerifier: String,
        redirectURI: String,
        device: DeviceMetadata
    ) async throws -> AuthTokens {
        let dto = ClientOAuthExchangeRequestDTO(
            code: code,
            codeVerifier: codeVerifier,
            redirectUri: redirectURI,
            device: device
        )
        let response: ClientAuthTokensDTO = try await sendJSON(
            method: "POST",
            path: "/v1/client/auth/oauth/exchange",
            body: dto
        )
        return response.toDomain()
    }

    public func loginWithApple(
        identityToken: String,
        authorizationCode: String?,
        device: DeviceMetadata
    ) async throws -> AuthTokens {
        let dto = ClientAppleLoginRequestDTO(
            identityToken: identityToken,
            authorizationCode: authorizationCode,
            device: device
        )
        let response: ClientAuthTokensDTO = try await sendJSON(
            method: "POST",
            path: "/v1/client/auth/apple",
            body: dto
        )
        return response.toDomain()
    }

    public func refreshTokens(refreshToken: String, hwid: String) async throws -> AuthTokens {
        let dto = ClientRefreshRequestDTO(refreshToken: refreshToken, hwid: hwid)
        let response: ClientAuthTokensDTO = try await sendJSON(
            method: "POST",
            path: "/v1/client/auth/refresh",
            body: dto
        )
        return response.toDomain()
    }

    public func logout(accessToken: String?, refreshToken: String?, hwid: String) async throws {
        let dto = ClientLogoutRequestDTO(refreshToken: refreshToken, hwid: hwid)
        try await sendNoContent(
            method: "POST",
            path: "/v1/client/auth/logout",
            accessToken: accessToken,
            body: dto
        )
    }

    public func fetchAccountSummary(accessToken: String) async throws -> AccountSummary {
        let dto: ClientAccountSummaryDTO = try await sendJSON(
            method: "GET",
            path: "/v1/client/account",
            accessToken: accessToken
        )
        return dto.toDomain()
    }

    public func fetchTrafficAccount(accessToken: String) async throws -> TrafficAccountSummary? {
        guard var components = URLComponents(url: endpointURL(path: "/v1/client/traffic"), resolvingAgainstBaseURL: false) else {
            return nil
        }
        components.queryItems = [URLQueryItem(name: "kind", value: "purchase")]
        guard let url = components.url else { return nil }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = AppDefaults.Timing.apiHTTPTimeoutSeconds
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("\(AppDefaults.ProtocolConstants.userAgentPrefix)/\(clientVersion)", forHTTPHeaderField: "User-Agent")
        request.setValue(clientVersion, forHTTPHeaderField: AppDefaults.ProtocolConstants.clientVersionHeader)
        request.setValue(contractVersion, forHTTPHeaderField: AppDefaults.ProtocolConstants.contractVersionHeader)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")

        let (data, http) = try await transport.data(for: request)
        if http.statusCode == 404 {
            return nil
        }
        guard (200..<300).contains(http.statusCode) else {
            throw Self.mapHTTPError(statusCode: http.statusCode, body: data)
        }
        do {
            let dto = try ContractJSONCoding.makeDecoder().decode(TrafficAccountDTO.self, from: data)
            return dto.toDomain()
        } catch {
            throw AurelixServiceError.decodingError(error.localizedDescription)
        }
    }

    public func fetchTrafficUsageEntries(
        accessToken: String,
        earliestPeriod: String?
    ) async throws -> [TrafficUsageEntry]? {
        let maxPages = 10
        var collected: [TrafficUsageEntry] = []
        var beforeRevision: Int?
        var snapshotRevision: Int?

        for _ in 0..<maxPages {
            guard var components = URLComponents(
                url: endpointURL(path: "/v1/client/traffic"),
                resolvingAgainstBaseURL: false
            ) else {
                return nil
            }
            var queryItems = [URLQueryItem(name: "kind", value: "usage")]
            if let beforeRevision {
                queryItems.append(URLQueryItem(name: "before", value: String(beforeRevision)))
            }
            if let snapshotRevision {
                queryItems.append(URLQueryItem(name: "revision", value: String(snapshotRevision)))
            }
            components.queryItems = queryItems
            guard let url = components.url else { return nil }

            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            request.timeoutInterval = AppDefaults.Timing.apiHTTPTimeoutSeconds
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            request.setValue("\(AppDefaults.ProtocolConstants.userAgentPrefix)/\(clientVersion)", forHTTPHeaderField: "User-Agent")
            request.setValue(clientVersion, forHTTPHeaderField: AppDefaults.ProtocolConstants.clientVersionHeader)
            request.setValue(contractVersion, forHTTPHeaderField: AppDefaults.ProtocolConstants.contractVersionHeader)
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")

            let (data, http) = try await transport.data(for: request)
            if http.statusCode == 404 {
                return nil
            }
            guard (200..<300).contains(http.statusCode) else {
                throw Self.mapHTTPError(statusCode: http.statusCode, body: data)
            }

            let dto: TrafficAccountDTO
            do {
                dto = try ContractJSONCoding.makeDecoder().decode(TrafficAccountDTO.self, from: data)
            } catch {
                throw AurelixServiceError.decodingError(error.localizedDescription)
            }

            if snapshotRevision == nil {
                snapshotRevision = dto.revision
            }

            let pageUsage = dto.entries.compactMap { $0.toUsageEntry() }
            collected.append(contentsOf: pageUsage)

            guard dto.hasMore == true, !dto.entries.isEmpty else {
                break
            }
            if let earliestPeriod,
               let oldestPeriod = dto.entries.compactMap(\.period).min(),
               oldestPeriod < earliestPeriod {
                break
            }
            guard let minRevision = dto.entries.compactMap(\.revision).min(), minRevision > 1 else {
                break
            }
            beforeRevision = minRevision
        }

        return collected
    }

    public func fetchDevices(accessToken: String) async throws -> [ClientDevice] {
        let request = try makeRequest(
            method: "GET",
            path: "/v1/client/devices",
            accessToken: accessToken
        )
        let (data, http) = try await transport.data(for: request)
        guard (200..<300).contains(http.statusCode) else {
            throw Self.mapHTTPError(statusCode: http.statusCode, body: data)
        }

        let decoder = ContractJSONCoding.makeDecoder()
        if let wrapped = try? decoder.decode(ClientDeviceListDTO.self, from: data) {
            return wrapped.devices
        }
        do {
            return try decoder.decode([ClientDevice].self, from: data)
        } catch {
            throw AurelixServiceError.decodingError(error.localizedDescription)
        }
    }

    public func bindDevice(
        membershipId: String,
        device: DeviceMetadata,
        accessToken: String
    ) async throws -> ClientDevice {
        let dto: ClientBindDeviceResponseDTO = try await sendJSON(
            method: "POST",
            path: "/v1/client/devices",
            accessToken: accessToken,
            body: ClientBindDeviceRequestDTO(membershipId: membershipId, device: device)
        )
        return dto.device
    }

    public func revokeDevice(deviceId: String, accessToken: String) async throws {
        let encoded = deviceId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? deviceId
        try await sendNoContent(
            method: "DELETE",
            path: "/v1/client/devices/\(encoded)",
            accessToken: accessToken
        )
    }

    public func fetchSubscription(
        membershipId: String,
        accessToken: String,
        ifNoneMatch: String?
    ) async throws -> SubscriptionFetchResult {
        let encoded = membershipId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? membershipId
        guard var components = URLComponents(url: endpointURL(path: "/v1/client/subscriptions/\(encoded)"), resolvingAgainstBaseURL: false) else {
            throw AurelixServiceError.invalidURL(baseURL.absoluteString)
        }
        components.queryItems = [
            URLQueryItem(name: "client", value: AurelixContractConstants.subscriptionClientName),
        ]
        guard let url = components.url else {
            throw AurelixServiceError.invalidURL(baseURL.absoluteString)
        }

        return try await LocalDevAurelixAPI.downloadSubscription(
            url: url,
            accessToken: accessToken,
            ifNoneMatch: ifNoneMatch,
            clientVersion: clientVersion,
            includeContractHeaders: true,
            transport: transport
        )
    }

    public func fetchDirectSubscription(
        url: URL,
        ifNoneMatch: String?
    ) async throws -> SubscriptionFetchResult {
        try await LocalDevAurelixAPI.downloadSubscription(
            url: url,
            accessToken: nil,
            ifNoneMatch: ifNoneMatch,
            clientVersion: clientVersion,
            includeContractHeaders: false,
            transport: transport
        )
    }

    // MARK: - HTTP Plumbing

    private func endpointURL(path: String) -> URL {
        let trimmed = path.hasPrefix("/") ? String(path.dropFirst()) : path
        return baseURL.appendingPathComponent(trimmed)
    }

    private func makeRequest(
        method: String,
        path: String,
        accessToken: String? = nil,
        body: Data? = nil
    ) throws -> URLRequest {
        var request = URLRequest(url: endpointURL(path: path))
        request.httpMethod = method
        request.timeoutInterval = AppDefaults.Timing.apiHTTPTimeoutSeconds
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("\(AppDefaults.ProtocolConstants.userAgentPrefix)/\(clientVersion)", forHTTPHeaderField: "User-Agent")
        request.setValue(clientVersion, forHTTPHeaderField: AppDefaults.ProtocolConstants.clientVersionHeader)
        request.setValue(contractVersion, forHTTPHeaderField: AppDefaults.ProtocolConstants.contractVersionHeader)

        if let accessToken {
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        }
        return request
    }

    private func sendJSON<Response: Decodable>(
        method: String,
        path: String,
        accessToken: String? = nil
    ) async throws -> Response {
        let request = try makeRequest(method: method, path: path, accessToken: accessToken)
        let (data, http) = try await transport.data(for: request)
        guard (200..<300).contains(http.statusCode) else {
            throw Self.mapHTTPError(statusCode: http.statusCode, body: data)
        }
        do {
            return try ContractJSONCoding.makeDecoder().decode(Response.self, from: data)
        } catch {
            throw AurelixServiceError.decodingError(error.localizedDescription)
        }
    }

    private func sendJSON<Body: Encodable, Response: Decodable>(
        method: String,
        path: String,
        accessToken: String? = nil,
        body: Body
    ) async throws -> Response {
        let encoded = try ContractJSONCoding.makeEncoder().encode(body)
        let request = try makeRequest(method: method, path: path, accessToken: accessToken, body: encoded)
        let (data, http) = try await transport.data(for: request)
        guard (200..<300).contains(http.statusCode) else {
            throw Self.mapHTTPError(statusCode: http.statusCode, body: data)
        }
        do {
            return try ContractJSONCoding.makeDecoder().decode(Response.self, from: data)
        } catch {
            throw AurelixServiceError.decodingError(error.localizedDescription)
        }
    }

    private func sendNoContent(
        method: String,
        path: String,
        accessToken: String? = nil
    ) async throws {
        let request = try makeRequest(method: method, path: path, accessToken: accessToken)
        let (data, http) = try await transport.data(for: request)
        guard (200..<300).contains(http.statusCode) else {
            throw Self.mapHTTPError(statusCode: http.statusCode, body: data)
        }
    }

    private func sendNoContent<Body: Encodable>(
        method: String,
        path: String,
        accessToken: String? = nil,
        body: Body
    ) async throws {
        let encoded = try ContractJSONCoding.makeEncoder().encode(body)
        let request = try makeRequest(method: method, path: path, accessToken: accessToken, body: encoded)
        let (data, http) = try await transport.data(for: request)
        guard (200..<300).contains(http.statusCode) else {
            throw Self.mapHTTPError(statusCode: http.statusCode, body: data)
        }
    }

    static func mapHTTPError(statusCode: Int, body: Data) -> AurelixServiceError {
        let parsed = try? ContractJSONCoding.makeDecoder().decode(ClientErrorResponseDTO.self, from: body)
        let code = parsed?.code?.uppercased()
        let fallbackMessage = String(data: body, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let message = parsed?.message ?? (fallbackMessage.isEmpty ? HTTPURLResponse.localizedString(forStatusCode: statusCode) : fallbackMessage)

        if statusCode == 426 || code == "CLIENT_UPGRADE_REQUIRED" {
            return .clientUpgradeRequired(message)
        }

        switch code {
        case "INVALID_CREDENTIALS":
            return .invalidCredentials(message)
        case "INVALID_OAUTH_CODE":
            return .invalidOAuthCode
        case "PKCE_VERIFICATION_FAILED":
            return .pkceVerificationFailed
        case "DEVICE_LIMIT_EXCEEDED":
            return .deviceLimitExceeded(message)
        case "MEMBERSHIP_INACTIVE", "PLAN_EXPIRED":
            return .membershipInactive(message)
        case "TOKEN_REUSE_DETECTED":
            return .tokenReuseDetected
        case "AUTH_REQUIRED", "INVALID_REFRESH_TOKEN":
            return .unauthorized(message)
        default:
            break
        }

        if statusCode == 401 {
            return .unauthorized(message)
        }

        return .httpError(statusCode: statusCode, code: parsed?.code, message: message)
    }
}
