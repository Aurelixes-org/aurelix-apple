import AurelixShared
import Foundation

/// Coordinates authentication, PKCE OAuth state verification, Keychain persistence,
/// and single-flight Refresh Token Rotation.
public actor AuthSessionManager {
    private let api: AurelixAPIProtocol
    private let keychain: KeychainStoreProtocol
    private let hwidProvider: HWIDProviding
    private let tokensKeychainKey: String

    private var currentTokens: AuthTokens?
    private var pendingPKCE: PKCEChallenge?
    private var inFlightRefresh: Task<AuthTokens, Error>?

    public init(
        api: AurelixAPIProtocol,
        keychain: KeychainStoreProtocol = KeychainStore(),
        hwidProvider: HWIDProviding = HWIDProvider(),
        tokensKeychainKey: String = "auth.tokens"
    ) {
        self.api = api
        self.keychain = keychain
        self.hwidProvider = hwidProvider
        self.tokensKeychainKey = tokensKeychainKey
    }

    public func currentSessionTokens() -> AuthTokens? {
        currentTokens
    }

    @discardableResult
    public func restoreSession() throws -> AuthTokens? {
        let loaded = try keychain.loadCodable(AuthTokens.self, forKey: tokensKeychainKey)
        currentTokens = loaded
        return loaded
    }

    @discardableResult
    public func loginWithPassword(email: String, password: String) async throws -> AuthTokens {
        let device = try hwidProvider.deviceMetadata()
        let tokens = try await api.loginWithPassword(email: email, password: password, device: device)
        try persistTokens(tokens)
        return tokens
    }

    @discardableResult
    public func loginWithApple(identityToken: String, authorizationCode: String?) async throws -> AuthTokens {
        let device = try hwidProvider.deviceMetadata()
        let tokens = try await api.loginWithApple(
            identityToken: identityToken,
            authorizationCode: authorizationCode,
            device: device
        )
        try persistTokens(tokens)
        return tokens
    }

    /// Generates a fresh PKCE (S256) challenge + random `state` and builds the
    /// Control desktop OAuth authorize URL for `ASWebAuthenticationSession`.
    public func prepareOAuthAuthorization(provider: OAuthProvider = .web) throws -> (url: URL, pkce: PKCEChallenge) {
        let pkce = try PKCEChallenge.generate()
        pendingPKCE = pkce

        let authBase = api.baseURL.appendingPathComponent(AppEndpoints.oauthAuthorizePath)
        guard var components = URLComponents(url: authBase, resolvingAgainstBaseURL: false) else {
            throw AurelixServiceError.invalidURL(authBase.absoluteString)
        }

        var items: [URLQueryItem] = [
            URLQueryItem(name: "state", value: pkce.state),
            URLQueryItem(name: "code_challenge", value: pkce.codeChallenge),
            URLQueryItem(name: "code_challenge_method", value: pkce.codeChallengeMethod),
            URLQueryItem(name: "redirect_uri", value: AurelixContractConstants.oauthRedirectURI),
        ]
        if let providerQuery = provider.queryValue {
            items.append(URLQueryItem(name: "provider", value: providerQuery))
        }
        components.queryItems = items

        guard let url = components.url else {
            throw AurelixServiceError.invalidURL(authBase.absoluteString)
        }
        return (url, pkce)
    }

    /// Validates the `aurelix://auth/callback?code=...&state=...` URL against the in-memory
    /// PKCE challenge and exchanges the single-use `code` + `code_verifier` for tokens.
    @discardableResult
    public func completeOAuthCallback(
        url: URL,
        expectedPKCE: PKCEChallenge? = nil
    ) async throws -> AuthTokens {
        guard let pkce = expectedPKCE ?? pendingPKCE else {
            throw AurelixServiceError.oauthStateMismatch
        }
        // Consume in-memory PKCE state immediately so it cannot be replayed.
        pendingPKCE = nil

        guard url.scheme?.lowercased() == AurelixContractConstants.callbackScheme else {
            throw AurelixServiceError.invalidURL(url.absoluteString)
        }

        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            throw AurelixServiceError.invalidURL(url.absoluteString)
        }

        let queryItems = components.queryItems ?? []
        let state = queryItems.first(where: { $0.name == "state" })?.value
        let code = queryItems.first(where: { $0.name == "code" })?.value
        let errorParam = queryItems.first(where: { $0.name == "error" })?.value

        if let errorParam, !errorParam.isEmpty {
            if errorParam == "access_denied" {
                throw AurelixServiceError.cancelled
            }
            throw AurelixServiceError.unauthorized("OAuth authorization failed: \(errorParam)")
        }

        guard let state, state == pkce.state else {
            throw AurelixServiceError.oauthStateMismatch
        }
        guard let code, !code.isEmpty else {
            throw AurelixServiceError.invalidOAuthCode
        }

        let device = try hwidProvider.deviceMetadata()
        let tokens = try await api.exchangeOAuthCode(
            code: code,
            codeVerifier: pkce.codeVerifier,
            redirectURI: AurelixContractConstants.oauthRedirectURI,
            device: device
        )
        try persistTokens(tokens)
        return tokens
    }

    /// Returns a valid access token, automatically performing single-flight
    /// Refresh Token Rotation when the current token is expired or nearing expiry.
    public func validAccessToken(forceRefresh: Bool = false, now: Date = Date()) async throws -> String {
        if currentTokens == nil {
            _ = try restoreSession()
        }
        guard let tokens = currentTokens else {
            throw AurelixServiceError.unauthorized("Not signed in.")
        }

        if !forceRefresh && !tokens.isExpired(now: now) {
            return tokens.accessToken
        }

        let refreshed = try await refreshTokensSingleFlight(using: tokens.refreshToken)
        return refreshed.accessToken
    }

    /// Performs a single-flight refresh when an API endpoint rejected `rejectedAccessToken`
    /// with 401 Unauthorized. If another caller already rotated to a newer non-expired access
    /// token while the rejected request was in flight, returns that newer token without
    /// triggering a duplicate refresh.
    public func refreshAccessTokenIfMatching(
        _ rejectedAccessToken: String,
        now: Date = Date()
    ) async throws -> String {
        if let existingTask = inFlightRefresh {
            let rotated = try await existingTask.value
            return rotated.accessToken
        }

        if currentTokens == nil {
            _ = try restoreSession()
        }
        guard let tokens = currentTokens else {
            throw AurelixServiceError.unauthorized("Not signed in.")
        }

        if tokens.accessToken != rejectedAccessToken && !tokens.isExpired(now: now) {
            return tokens.accessToken
        }

        let refreshed = try await refreshTokensSingleFlight(using: tokens.refreshToken)
        return refreshed.accessToken
    }

    public func logout() async {
        let accessToken = currentTokens?.accessToken
        let refreshToken = currentTokens?.refreshToken
        let hwid = try? hwidProvider.hwid()

        if let hwid {
            try? await api.logout(accessToken: accessToken, refreshToken: refreshToken, hwid: hwid)
        }

        clearLocalSession()
    }

    public func clearLocalSession() {
        currentTokens = nil
        pendingPKCE = nil
        inFlightRefresh?.cancel()
        inFlightRefresh = nil
        try? keychain.deleteValue(forKey: tokensKeychainKey)
    }

    // MARK: - Single-Flight Refresh Token Rotation

    private func refreshTokensSingleFlight(using refreshToken: String) async throws -> AuthTokens {
        if let existingTask = inFlightRefresh {
            return try await existingTask.value
        }

        let api = self.api
        let hwid = try hwidProvider.hwid()

        let task = Task<AuthTokens, Error> {
            try await api.refreshTokens(refreshToken: refreshToken, hwid: hwid)
        }
        inFlightRefresh = task

        do {
            let rotated = try await task.value
            inFlightRefresh = nil
            try persistTokens(rotated)
            return rotated
        } catch {
            inFlightRefresh = nil
            if let serviceError = error as? AurelixServiceError {
                switch serviceError {
                case .tokenReuseDetected, .unauthorized:
                    clearLocalSession()
                default:
                    break
                }
            }
            throw error
        }
    }

    private func persistTokens(_ tokens: AuthTokens) throws {
        try keychain.saveCodable(tokens, forKey: tokensKeychainKey)
        currentTokens = tokens
    }
}
