import AurelixShared
import Foundation
import MihomoCore

/// Offline/local-development implementation of `AurelixAPIProtocol` for M1–M3.
///
/// - Simulates Control auth (including Refresh Token Rotation + reuse detection),
///   account summary, and device management without requiring a live backend.
/// - Performs real HTTP downloads for `fetchDirectSubscription(url:ifNoneMatch:)`
///   so real Mihomo subscription URLs & `subscription-userinfo` headers work end-to-end.
public actor LocalDevAurelixAPI: AurelixAPIProtocol {
    public nonisolated let baseURL: URL
    private let transport: HTTPTransport
    private let clientVersion: String

    private var currentEmail: String = "dev@aurelixes.link"
    private var currentRefreshToken: String?
    private var retiredRefreshTokens: Set<String> = []
    private var boundHWID: String?
    private var devices: [ClientDevice] = []
    private var manualSubscriptionURL: URL?

    public init(
        baseURL: URL = URL(string: "http://127.0.0.1:8787")!,
        transport: HTTPTransport = URLSessionHTTPTransport(),
        clientVersion: String = HWIDProvider.defaultAppVersion(),
        manualSubscriptionURL: URL? = nil
    ) {
        self.baseURL = baseURL
        self.transport = transport
        self.clientVersion = clientVersion
        self.manualSubscriptionURL = manualSubscriptionURL
    }

    public func setManualSubscriptionURL(_ url: URL?) {
        self.manualSubscriptionURL = url
    }

    public func loginWithPassword(
        email: String,
        password: String,
        device: DeviceMetadata
    ) async throws -> AuthTokens {
        let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedEmail.isEmpty, trimmedEmail.contains("@"), !password.isEmpty else {
            throw AurelixServiceError.invalidCredentials("Please enter a valid email and password.")
        }

        currentEmail = trimmedEmail
        registerDevice(device)
        return issueTokenPair(for: device.hwid)
    }

    public func exchangeOAuthCode(
        code: String,
        codeVerifier: String,
        redirectURI: String,
        device: DeviceMetadata
    ) async throws -> AuthTokens {
        guard !code.isEmpty else {
            throw AurelixServiceError.invalidOAuthCode
        }
        guard redirectURI == AurelixContractConstants.oauthRedirectURI else {
            throw AurelixServiceError.pkceVerificationFailed
        }
        guard (43...128).contains(codeVerifier.count) else {
            throw AurelixServiceError.pkceVerificationFailed
        }

        registerDevice(device)
        return issueTokenPair(for: device.hwid)
    }

    public func loginWithApple(
        identityToken: String,
        authorizationCode: String?,
        device: DeviceMetadata
    ) async throws -> AuthTokens {
        guard !identityToken.isEmpty else {
            throw AurelixServiceError.invalidCredentials("Missing Apple identity token.")
        }

        currentEmail = "apple-dev@aurelixes.link"
        registerDevice(device)
        return issueTokenPair(for: device.hwid)
    }

    public func refreshTokens(refreshToken: String, hwid: String) async throws -> AuthTokens {
        if retiredRefreshTokens.contains(refreshToken) {
            // Simulate Refresh Token Rotation reuse detection -> revoke entire family.
            currentRefreshToken = nil
            retiredRefreshTokens.removeAll()
            throw AurelixServiceError.tokenReuseDetected
        }

        guard let active = currentRefreshToken, active == refreshToken else {
            throw AurelixServiceError.unauthorized("Refresh token is invalid or expired.")
        }
        if let boundHWID, boundHWID != hwid {
            throw AurelixServiceError.unauthorized("Refresh token does not match this device HWID.")
        }

        retiredRefreshTokens.insert(active)
        return issueTokenPair(for: hwid)
    }

    public func logout(accessToken: String?, refreshToken: String?, hwid: String) async throws {
        currentRefreshToken = nil
        retiredRefreshTokens.removeAll()
        boundHWID = nil
    }

    public func fetchAccountSummary(accessToken: String) async throws -> AccountSummary {
        guard !accessToken.isEmpty else {
            throw AurelixServiceError.unauthorized(nil)
        }

        let now = Date()
        let startsAt = now.addingTimeInterval(-15 * 24 * 3600)
        let expiresAt = now.addingTimeInterval(30 * 24 * 3600)
        let totalBytes: Int64 = 500 * 1024 * 1024 * 1024 // 500 GiB
        let usedBytes: Int64 = 128 * 1024 * 1024 * 1024  // 128 GiB

        let usage = UsageSummary(
            rawUplinkBytes: 28 * 1024 * 1024 * 1024,
            rawDownlinkBytes: 100 * 1024 * 1024 * 1024,
            rawTotalBytes: usedBytes,
            billedUplinkBytes: 28 * 1024 * 1024 * 1024,
            billedDownlinkBytes: 100 * 1024 * 1024 * 1024,
            billedTotalBytes: usedBytes,
            collectedAt: now,
            complete: true,
            stale: false,
            period: "current-cycle"
        )

        let membership = SubscriptionPlan(
            membershipId: "00000000-0000-4000-8000-000000000001",
            planId: "00000000-0000-4000-8000-000000000101",
            planName: "Aurelix Pro (Local Dev)",
            planNameEn: "Aurelix Pro (Local Dev)",
            planType: .shared,
            subscriptionType: .subscription,
            startsAt: startsAt,
            expiresAt: expiresAt,
            monthlyTrafficBytes: totalBytes,
            usedTrafficBytes: usedBytes,
            connectionCode: "00000000-0000-4000-8000-00000000c0de",
            status: .applied,
            serviceState: .active,
            usage: usage,
            rotatedAt: startsAt,
            nextRotationAt: expiresAt
        )

        return AccountSummary(
            user: UserProfile(id: "usr_local_dev_001", email: currentEmail, status: "active"),
            subscription: SubscriptionCredentials(
                url: manualSubscriptionURL?.absoluteString ?? "https://aurelixes.link/sub/local-dev-token?client=aurelix-macos",
                token: "local_dev_subscription_token_43_chars_00000",
                rotatedAt: startsAt,
                nextRotationAt: expiresAt
            ),
            memberships: [membership],
            deviceLimit: 5
        )
    }

    public func fetchTrafficAccount(accessToken: String) async throws -> TrafficAccountSummary? {
        guard !accessToken.isEmpty else {
            throw AurelixServiceError.unauthorized(nil)
        }
        return TrafficAccountSummary(
            balanceBytes: 70_000_000_000,
            entries: [
                TrafficPackEntry(
                    operationId: "dev_pack_001",
                    deltaBytes: 100_000_000_000,
                    remainingBytes: 70_000_000_000,
                    createdAt: Date().addingTimeInterval(-7 * 24 * 3600)
                ),
            ]
        )
    }

    public func fetchTrafficUsageEntries(
        accessToken: String,
        earliestPeriod: String?
    ) async throws -> [TrafficUsageEntry]? {
        guard !accessToken.isEmpty else {
            throw AurelixServiceError.unauthorized(nil)
        }
        return []
    }

    public func fetchDevices(accessToken: String) async throws -> [ClientDevice] {
        guard !accessToken.isEmpty else {
            throw AurelixServiceError.unauthorized(nil)
        }
        return devices
    }

    public func bindDevice(
        membershipId: String,
        device: DeviceMetadata,
        accessToken: String
    ) async throws -> ClientDevice {
        guard !accessToken.isEmpty else {
            throw AurelixServiceError.unauthorized(nil)
        }
        if let existing = devices.first(where: { $0.hwid == device.hwid && ($0.membershipId == nil || $0.membershipId == membershipId) }) {
            return existing
        }
        let now = Date()
        let bound = ClientDevice(
            id: UUID().uuidString,
            membershipId: membershipId,
            hwid: device.hwid,
            deviceName: device.deviceName,
            osVersion: device.osVersion,
            arch: device.arch,
            appVersion: device.appVersion,
            lastSeenAt: now,
            createdAt: now,
            isCurrent: true
        )
        devices.append(bound)
        return bound
    }

    public func revokeDevice(deviceId: String, accessToken: String) async throws {
        guard !accessToken.isEmpty else {
            throw AurelixServiceError.unauthorized(nil)
        }
        devices.removeAll { $0.id == deviceId }
    }

    public func fetchSubscription(
        membershipId: String,
        accessToken: String,
        ifNoneMatch: String?
    ) async throws -> SubscriptionFetchResult {
        guard !accessToken.isEmpty else {
            throw AurelixServiceError.unauthorized(nil)
        }

        if let manualSubscriptionURL {
            return try await fetchDirectSubscription(url: manualSubscriptionURL, ifNoneMatch: ifNoneMatch)
        }

        let mockETag = "\"local-dev-\(membershipId)-v1\""
        if let ifNoneMatch, ifNoneMatch == mockETag {
            return .notModified(etag: mockETag)
        }

        let yaml = Self.defaultLocalDevYAML()
        let userInfo = SubscriptionUserInfo(
            upload: 28 * 1024 * 1024 * 1024,
            download: 100 * 1024 * 1024 * 1024,
            total: 500 * 1024 * 1024 * 1024,
            expire: Date().addingTimeInterval(30 * 24 * 3600)
        )
        return .updated(
            SubscriptionPayload(
                yamlContent: yaml,
                userInfo: userInfo,
                updateIntervalHours: 12,
                etag: mockETag,
                suggestedName: "Aurelix Pro (Local Dev)"
            )
        )
    }

    public func fetchDirectSubscription(
        url: URL,
        ifNoneMatch: String?
    ) async throws -> SubscriptionFetchResult {
        try await Self.downloadSubscription(
            url: url,
            accessToken: nil,
            ifNoneMatch: ifNoneMatch,
            clientVersion: clientVersion,
            includeContractHeaders: false,
            transport: transport
        )
    }

    // MARK: - Helpers

    private func issueTokenPair(for hwid: String) -> AuthTokens {
        let access = "dev_acc_\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))"
        let refresh = "dev_ref_\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))"
        currentRefreshToken = refresh
        boundHWID = hwid
        return AuthTokens(
            accessToken: access,
            refreshToken: refresh,
            expiresAt: Date().addingTimeInterval(30 * 60),
            tokenType: "Bearer"
        )
    }

    private func registerDevice(_ metadata: DeviceMetadata) {
        let now = Date()
        devices = devices.map { existing in
            ClientDevice(
                id: existing.id,
                hwid: existing.hwid,
                deviceName: existing.deviceName,
                osVersion: existing.osVersion,
                arch: existing.arch,
                appVersion: existing.appVersion,
                lastSeenAt: existing.lastSeenAt,
                createdAt: existing.createdAt,
                isCurrent: existing.hwid == metadata.hwid
            )
        }

        if let idx = devices.firstIndex(where: { $0.hwid == metadata.hwid }) {
            let existing = devices[idx]
            devices[idx] = ClientDevice(
                id: existing.id,
                hwid: metadata.hwid,
                deviceName: metadata.deviceName,
                osVersion: metadata.osVersion,
                arch: metadata.arch,
                appVersion: metadata.appVersion,
                lastSeenAt: now,
                createdAt: existing.createdAt,
                isCurrent: true
            )
        } else {
            devices.insert(
                ClientDevice(
                    id: "dev_\(String(metadata.hwid.prefix(12)))",
                    hwid: metadata.hwid,
                    deviceName: metadata.deviceName,
                    osVersion: metadata.osVersion,
                    arch: metadata.arch,
                    appVersion: metadata.appVersion,
                    lastSeenAt: now,
                    createdAt: now,
                    isCurrent: true
                ),
                at: 0
            )
        }
    }

    static func defaultLocalDevYAML() -> String {
        """
        mixed-port: \(AppDefaults.Network.defaultMixedPort)
        allow-lan: false
        mode: rule
        log-level: \(AppDefaults.Network.defaultLogLevel)
        proxies: []
        proxy-groups:
          - name: \(AppDefaults.ProtocolConstants.defaultProxyGroupName)
            type: select
            proxies:
              - \(AppDefaults.ProtocolConstants.directAction)
        rules:
          - MATCH,\(AppDefaults.ProtocolConstants.defaultProxyGroupName)
        """
    }

    static func downloadSubscription(
        url: URL,
        accessToken: String?,
        ifNoneMatch: String?,
        clientVersion: String,
        includeContractHeaders: Bool,
        transport: HTTPTransport
    ) async throws -> SubscriptionFetchResult {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            throw AurelixServiceError.invalidURL(url.absoluteString)
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = AppDefaults.Timing.directSubscriptionTimeoutSeconds
        request.setValue("clash-verge/v2.0.0 \(AppDefaults.ProtocolConstants.userAgentPrefix)/\(clientVersion)", forHTTPHeaderField: "User-Agent")
        request.setValue("text/yaml, text/plain;q=0.9, */*;q=0.8", forHTTPHeaderField: "Accept")

        if includeContractHeaders {
            request.setValue(clientVersion, forHTTPHeaderField: AppDefaults.ProtocolConstants.clientVersionHeader)
            request.setValue(AurelixContractConstants.contractVersion, forHTTPHeaderField: AppDefaults.ProtocolConstants.contractVersionHeader)
        }
        if let accessToken {
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        }
        if let ifNoneMatch, !ifNoneMatch.isEmpty {
            request.setValue(ifNoneMatch, forHTTPHeaderField: "If-None-Match")
        }

        let (data, http) = try await transport.data(for: request)

        if http.statusCode == 304 {
            let etag = SubscriptionHeaderParser.headerValue(named: "ETag", in: http) ?? ifNoneMatch
            return .notModified(etag: etag)
        }

        if !(200..<300).contains(http.statusCode) {
            throw LiveAurelixAPI.mapHTTPError(statusCode: http.statusCode, body: data)
        }

        guard let yaml = String(data: data, encoding: .utf8) else {
            throw AurelixServiceError.decodingError("Subscription body is not valid UTF-8.")
        }

        let userInfo = SubscriptionHeaderParser.parseUserInfo(
            SubscriptionHeaderParser.headerValue(named: "subscription-userinfo", in: http)
        )
        let interval = SubscriptionHeaderParser.parseUpdateIntervalHours(
            SubscriptionHeaderParser.headerValue(named: "profile-update-interval", in: http)
        )
        let etag = SubscriptionHeaderParser.headerValue(named: "ETag", in: http)
        let suggestedName = SubscriptionHeaderParser.parseSuggestedFilename(
            contentDisposition: SubscriptionHeaderParser.headerValue(named: "Content-Disposition", in: http)
        ) ?? url.host

        return .updated(
            SubscriptionPayload(
                yamlContent: yaml,
                userInfo: userInfo,
                updateIntervalHours: interval,
                etag: etag,
                suggestedName: suggestedName
            )
        )
    }
}
