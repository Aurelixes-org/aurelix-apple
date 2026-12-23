import Foundation

public protocol HTTPTransport: Sendable {
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public struct URLSessionHTTPTransport: HTTPTransport, Sendable {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw AurelixServiceError.networkError(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw AurelixServiceError.networkError("Received non-HTTP response.")
        }
        return (data, http)
    }
}

/// Anti-corruption layer between Aurelix macOS client logic and Control wire APIs.
public protocol AurelixAPIProtocol: Sendable {
    var baseURL: URL { get }

    func loginWithPassword(email: String, password: String, device: DeviceMetadata) async throws -> AuthTokens
    func exchangeOAuthCode(
        code: String,
        codeVerifier: String,
        redirectURI: String,
        device: DeviceMetadata
    ) async throws -> AuthTokens
    func loginWithApple(
        identityToken: String,
        authorizationCode: String?,
        device: DeviceMetadata
    ) async throws -> AuthTokens
    func refreshTokens(refreshToken: String, hwid: String) async throws -> AuthTokens
    func logout(accessToken: String?, refreshToken: String?, hwid: String) async throws

    func fetchAccountSummary(accessToken: String) async throws -> AccountSummary
    func fetchTrafficAccount(accessToken: String) async throws -> TrafficAccountSummary?
    /// Fetches traffic-pack usage debit entries (`GET /v1/client/traffic?kind=usage`), stopping
    /// pagination once entries fall before `earliestPeriod` (`YYYY-MM`). Returns `nil` on HTTP 404.
    func fetchTrafficUsageEntries(
        accessToken: String,
        earliestPeriod: String?
    ) async throws -> [TrafficUsageEntry]?
    func fetchDevices(accessToken: String) async throws -> [ClientDevice]
    func bindDevice(membershipId: String, device: DeviceMetadata, accessToken: String) async throws -> ClientDevice
    func revokeDevice(deviceId: String, accessToken: String) async throws

    func fetchSubscription(
        membershipId: String,
        accessToken: String,
        ifNoneMatch: String?
    ) async throws -> SubscriptionFetchResult

    func fetchDirectSubscription(
        url: URL,
        ifNoneMatch: String?
    ) async throws -> SubscriptionFetchResult
}
