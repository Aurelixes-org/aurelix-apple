import AurelixService
import AurelixShared
import Foundation
import XCTest

private actor MockHTTPTransport: HTTPTransport {
    private var handler: @Sendable (URLRequest) throws -> (Data, HTTPURLResponse)
    private(set) var recordedRequests: [URLRequest] = []

    init(handler: @escaping @Sendable (URLRequest) throws -> (Data, HTTPURLResponse)) {
        self.handler = handler
    }

    func setHandler(_ newHandler: @escaping @Sendable (URLRequest) throws -> (Data, HTTPURLResponse)) {
        handler = newHandler
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        recordedRequests.append(request)
        return try handler(request)
    }

    func requestCount() -> Int {
        recordedRequests.count
    }

    func lastRequest() -> URLRequest? {
        recordedRequests.last
    }
}

private actor CountingRefreshAPI: AurelixAPIProtocol {
    nonisolated let baseURL = URL(string: "https://aurelixes.link")!
    private(set) var refreshCallCount = 0
    private var shouldThrowReuse = false

    func setShouldThrowReuse(_ value: Bool) {
        shouldThrowReuse = value
    }

    func loginWithPassword(email: String, password: String, device: DeviceMetadata) async throws -> AuthTokens {
        AuthTokens(accessToken: "acc_1", refreshToken: "ref_1", expiresAt: Date().addingTimeInterval(3600))
    }

    func exchangeOAuthCode(code: String, codeVerifier: String, redirectURI: String, device: DeviceMetadata) async throws -> AuthTokens {
        AuthTokens(accessToken: "acc_oauth", refreshToken: "ref_oauth", expiresAt: Date().addingTimeInterval(3600))
    }

    func loginWithApple(identityToken: String, authorizationCode: String?, device: DeviceMetadata) async throws -> AuthTokens {
        AuthTokens(accessToken: "acc_apple", refreshToken: "ref_apple", expiresAt: Date().addingTimeInterval(3600))
    }

    func refreshTokens(refreshToken: String, hwid: String) async throws -> AuthTokens {
        refreshCallCount += 1
        try await Task.sleep(nanoseconds: 50_000_000)
        if shouldThrowReuse {
            throw AurelixServiceError.tokenReuseDetected
        }
        return AuthTokens(
            accessToken: "acc_rotated_\(refreshCallCount)",
            refreshToken: "ref_rotated_\(refreshCallCount)",
            expiresAt: Date().addingTimeInterval(3600)
        )
    }

    func logout(accessToken: String?, refreshToken: String?, hwid: String) async throws {}

    func fetchAccountSummary(accessToken: String) async throws -> AccountSummary {
        throw AurelixServiceError.unauthorized(nil)
    }

    func fetchTrafficAccount(accessToken: String) async throws -> TrafficAccountSummary? { nil }
    func fetchTrafficUsageEntries(accessToken: String, earliestPeriod: String?) async throws -> [TrafficUsageEntry]? { [] }

    func fetchDevices(accessToken: String) async throws -> [ClientDevice] { [] }
    func bindDevice(membershipId: String, device: DeviceMetadata, accessToken: String) async throws -> ClientDevice {
        ClientDevice(
            id: UUID().uuidString,
            membershipId: membershipId,
            hwid: device.hwid,
            deviceName: device.deviceName,
            osVersion: device.osVersion,
            arch: device.arch,
            appVersion: device.appVersion,
            lastSeenAt: Date(),
            createdAt: Date(),
            isCurrent: true
        )
    }
    func revokeDevice(deviceId: String, accessToken: String) async throws {}

    func fetchSubscription(membershipId: String, accessToken: String, ifNoneMatch: String?) async throws -> SubscriptionFetchResult {
        .notModified(etag: ifNoneMatch)
    }

    func fetchDirectSubscription(url: URL, ifNoneMatch: String?) async throws -> SubscriptionFetchResult {
        .notModified(etag: ifNoneMatch)
    }
}

final class AurelixServiceTests: XCTestCase {

    // MARK: - HWIDProvider

    func testHWIDProviderProducesDeterministicSHA256Hex() throws {
        let provider = HWIDProvider(
            appSalt: "test-salt",
            platformUUIDReader: { "11111111-2222-3333-4444-555555555555" },
            appVersionProvider: { "1.0.0" },
            deviceNameProvider: { "Test MacBook Pro" }
        )

        let hwid1 = try provider.hwid()
        let hwid2 = try provider.hwid()

        XCTAssertEqual(hwid1, hwid2)
        XCTAssertEqual(hwid1.count, 64)
        XCTAssertTrue(hwid1.allSatisfy { ("0"..."9").contains($0) || ("a"..."f").contains($0) })

        let meta = try provider.deviceMetadata()
        XCTAssertEqual(meta.hwid, hwid1)
        XCTAssertEqual(meta.appVersion, "1.0.0")
        XCTAssertEqual(meta.deviceName, "Test MacBook Pro")
        XCTAssertFalse(meta.osVersion.isEmpty)
    }

    func testHWIDProviderThrowsWhenPlatformUUIDMissing() {
        let provider = HWIDProvider(platformUUIDReader: { nil })
        XCTAssertThrowsError(try provider.hwid()) { error in
            XCTAssertEqual(error as? AurelixServiceError, .hwidUnavailable)
        }
    }

    // MARK: - PKCEChallenge

    func testPKCEChallengeS256Verification() throws {
        let pkce1 = try PKCEChallenge.generate()
        let pkce2 = try PKCEChallenge.generate()

        XCTAssertEqual(pkce1.codeChallengeMethod, "S256")
        XCTAssertGreaterThanOrEqual(pkce1.codeVerifier.count, 43)
        XCTAssertNotEqual(pkce1.state, pkce2.state)
        XCTAssertTrue(PKCEChallenge.verify(codeVerifier: pkce1.codeVerifier, against: pkce1.codeChallenge))
        XCTAssertFalse(PKCEChallenge.verify(codeVerifier: pkce2.codeVerifier, against: pkce1.codeChallenge))
    }

    // MARK: - SubscriptionHeaderParser

    func testSubscriptionUserInfoParsing() {
        let header = "upload=1048576; download=2097152; total=10737418240; expire=1767225600"
        let info = SubscriptionHeaderParser.parseUserInfo(header)

        XCTAssertNotNil(info)
        XCTAssertEqual(info?.upload, 1_048_576)
        XCTAssertEqual(info?.download, 2_097_152)
        XCTAssertEqual(info?.total, 10_737_418_240)
        XCTAssertEqual(info?.usedBytes, 3_145_728)
        XCTAssertEqual(info?.expire, Date(timeIntervalSince1970: 1_767_225_600))
    }

    func testSubscriptionUserInfoParsingCaseInsensitiveAndZeroExpire() {
        let header = "Download=500; UPLOAD=250; Total=1000; expire=0"
        let info = SubscriptionHeaderParser.parseUserInfo(header)

        XCTAssertEqual(info?.upload, 250)
        XCTAssertEqual(info?.download, 500)
        XCTAssertEqual(info?.total, 1000)
        XCTAssertNil(info?.expire)
        XCTAssertEqual(info?.usageFraction ?? 0, 0.75, accuracy: 0.0001)
    }

    func testContentDispositionFilenameParsing() {
        let utf8Header = "attachment; filename=\"fallback.yaml\"; filename*=UTF-8''Aurelix%20Pro.yaml"
        XCTAssertEqual(SubscriptionHeaderParser.parseSuggestedFilename(contentDisposition: utf8Header), "Aurelix Pro.yaml")

        let basicHeader = "attachment; filename=\"my-nodes.yaml\""
        XCTAssertEqual(SubscriptionHeaderParser.parseSuggestedFilename(contentDisposition: basicHeader), "my-nodes.yaml")
    }

    // MARK: - LiveAurelixAPI Contract Mapping & Error Handling

    func testLiveAPIDecodesAccountSummaryWithUnknownEnumFallbacks() async throws {
        let json = """
        {
          "user": { "id": "usr_123", "email": "alice@example.com", "status": "active" },
          "subscription": {
            "url": "https://aurelixes.link/sub/abc",
            "token": "0123456789abcdefghijklmnopqrstuvwxyzABCDEFG",
            "rotatedAt": "2026-01-01T00:00:00Z",
            "nextRotationAt": null
          },
          "memberships": [
            {
              "membershipId": "11111111-1111-4111-8111-111111111111",
              "planId": "22222222-2222-4222-8222-222222222222",
              "planName": "Future Enterprise",
              "planNameEn": "Future Enterprise",
              "planType": "future_tier",
              "subscriptionType": "subscription",
              "startsAt": "2026-01-01T00:00:00Z",
              "expiresAt": "2027-01-01T00:00:00Z",
              "monthlyTrafficBytes": "1099511627776",
              "usedTrafficBytes": "1073741824",
              "connectionCode": "33333333-3333-4333-8333-333333333333",
              "status": "brand-new-status",
              "serviceState": "active",
              "rotatedAt": null,
              "nextRotationAt": null
            }
          ],
          "deviceLimit": 5
        }
        """

        let transport = MockHTTPTransport { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/json"]
            )!
            return (Data(json.utf8), response)
        }

        let api = LiveAurelixAPI(
            baseURL: URL(string: "https://aurelixes.link")!,
            clientVersion: "1.2.3",
            contractVersion: "0.1.0",
            transport: transport
        )

        let summary = try await api.fetchAccountSummary(accessToken: "test-access-token")
        XCTAssertEqual(summary.user.email, "alice@example.com")
        XCTAssertEqual(summary.deviceLimit, 5)
        XCTAssertEqual(summary.memberships.count, 1)
        XCTAssertEqual(summary.memberships[0].planType, .unknown("future_tier"))
        XCTAssertEqual(summary.memberships[0].status, .unknown("brand-new-status"))
        XCTAssertEqual(summary.memberships[0].monthlyTrafficBytes, 1_099_511_627_776)

        let lastReq = await transport.lastRequest()
        let req = try XCTUnwrap(lastReq)
        XCTAssertEqual(req.value(forHTTPHeaderField: "X-Client-Version"), "1.2.3")
        XCTAssertEqual(req.value(forHTTPHeaderField: "X-Contract-Version"), "0.1.0")
        XCTAssertEqual(req.value(forHTTPHeaderField: "Authorization"), "Bearer test-access-token")
    }

    func testLiveAPIMaps426UpgradeRequiredAndStructuredErrors() async {
        let body = #"{"code":"CLIENT_UPGRADE_REQUIRED","message":"Minimum version is 2.0.0"}"#
        let transport = MockHTTPTransport { request in
            let response = HTTPURLResponse(url: request.url!, statusCode: 426, httpVersion: nil, headerFields: nil)!
            return (Data(body.utf8), response)
        }

        let api = LiveAurelixAPI(transport: transport)
        do {
            _ = try await api.fetchAccountSummary(accessToken: "token")
            XCTFail("Expected clientUpgradeRequired error")
        } catch let error as AurelixServiceError {
            XCTAssertEqual(error, .clientUpgradeRequired("Minimum version is 2.0.0"))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    // MARK: - AuthSessionManager

    func testAuthSessionManagerPasswordLoginPersistsAndRestoresFromKeychain() async throws {
        let keychain = InMemoryKeychainStore()
        let hwidProvider = HWIDProvider(platformUUIDReader: { "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE" })
        let api = LocalDevAurelixAPI()

        let manager = AuthSessionManager(api: api, keychain: keychain, hwidProvider: hwidProvider)
        let tokens = try await manager.loginWithPassword(email: "user@aurelixes.link", password: "secret")

        let restoredManager = AuthSessionManager(api: api, keychain: keychain, hwidProvider: hwidProvider)
        let restored = try await restoredManager.restoreSession()
        XCTAssertEqual(restored?.accessToken, tokens.accessToken)
        XCTAssertEqual(restored?.refreshToken, tokens.refreshToken)
    }

    func testAuthSessionManagerRejectsOAuthStateMismatch() async throws {
        let keychain = InMemoryKeychainStore()
        let hwidProvider = HWIDProvider(platformUUIDReader: { "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE" })
        let api = LocalDevAurelixAPI()
        let manager = AuthSessionManager(api: api, keychain: keychain, hwidProvider: hwidProvider)

        _ = try await manager.prepareOAuthAuthorization(provider: .google)
        let tamperedCallback = URL(string: "aurelix://auth/callback?code=valid_code&state=wrong_state")!

        do {
            _ = try await manager.completeOAuthCallback(url: tamperedCallback)
            XCTFail("Expected oauthStateMismatch")
        } catch let error as AurelixServiceError {
            XCTAssertEqual(error, .oauthStateMismatch)
        }
    }

    func testAuthSessionManagerCoalescesConcurrentRefreshTokenRotation() async throws {
        let keychain = InMemoryKeychainStore()
        let hwidProvider = HWIDProvider(platformUUIDReader: { "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE" })
        let expiredTokens = AuthTokens(
            accessToken: "expired_access",
            refreshToken: "initial_refresh",
            expiresAt: Date().addingTimeInterval(-10)
        )
        try keychain.saveCodable(expiredTokens, forKey: "auth.tokens")

        let api = CountingRefreshAPI()
        let manager = AuthSessionManager(api: api, keychain: keychain, hwidProvider: hwidProvider)

        async let t1 = manager.validAccessToken()
        async let t2 = manager.validAccessToken()
        async let t3 = manager.validAccessToken()

        let results = try await [t1, t2, t3]
        let callCount = await api.refreshCallCount
        XCTAssertEqual(callCount, 1)
        XCTAssertEqual(results, ["acc_rotated_1", "acc_rotated_1", "acc_rotated_1"])
    }

    func testAuthSessionManagerClearsKeychainOnTokenReuseDetected() async throws {
        let keychain = InMemoryKeychainStore()
        let hwidProvider = HWIDProvider(platformUUIDReader: { "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE" })
        let expiredTokens = AuthTokens(
            accessToken: "expired_access",
            refreshToken: "reused_refresh",
            expiresAt: Date().addingTimeInterval(-10)
        )
        try keychain.saveCodable(expiredTokens, forKey: "auth.tokens")

        let api = CountingRefreshAPI()
        await api.setShouldThrowReuse(true)
        let manager = AuthSessionManager(api: api, keychain: keychain, hwidProvider: hwidProvider)

        do {
            _ = try await manager.validAccessToken()
            XCTFail("Expected tokenReuseDetected")
        } catch let error as AurelixServiceError {
            XCTAssertEqual(error, .tokenReuseDetected)
        }

        let storedAfter = try keychain.loadData(forKey: "auth.tokens")
        XCTAssertNil(storedAfter)
    }

    // MARK: - ProfileManager

    func testProfileManagerSyncsSubscriptionAndHandles304NotModified() async throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("aurelix-profile-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let paths = AppPaths(applicationSupportDirectory: tempRoot)
        let sampleYAML = """
        mixed-port: 7890
        mode: rule
        proxies: []
        rules:
          - MATCH,DIRECT
        """

        let transport = MockHTTPTransport { request in
            if request.value(forHTTPHeaderField: "If-None-Match") == "\"etag-v1\"" {
                let notModified = HTTPURLResponse(
                    url: request.url!,
                    statusCode: 304,
                    httpVersion: "HTTP/1.1",
                    headerFields: ["ETag": "\"etag-v1\""]
                )!
                return (Data(), notModified)
            }

            let ok = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: [
                    "ETag": "\"etag-v1\"",
                    "subscription-userinfo": "upload=100; download=400; total=1000; expire=1800000000",
                    "profile-update-interval": "12",
                    "Content-Disposition": "attachment; filename=\"Aurelix-Test.yaml\"",
                ]
            )!
            return (Data(sampleYAML.utf8), ok)
        }

        let api = LocalDevAurelixAPI(transport: transport)
        let manager = ProfileManager(paths: paths)
        let subURL = URL(string: "https://sub.example.com/mihomo.yaml")!

        // First sync -> 200 OK
        let first = try await manager.syncDirectSubscription(url: subURL, api: api)
        XCTAssertTrue(first.didChangeContent)
        XCTAssertEqual(first.profile.name, "Aurelix-Test.yaml")
        XCTAssertEqual(first.profile.etag, "\"etag-v1\"")
        XCTAssertEqual(first.profile.updateIntervalHours, 12)
        XCTAssertEqual(first.profile.userInfo?.usedBytes, 500)
        XCTAssertEqual(first.profile.userInfo?.total, 1000)

        let savedYAML = try await manager.readYAML(for: first.profile.id)
        XCTAssertEqual(savedYAML, sampleYAML)

        // Second sync -> sends If-None-Match and receives 304 Not Modified
        let second = try await manager.syncDirectSubscription(url: subURL, api: api)
        XCTAssertFalse(second.didChangeContent)
        XCTAssertEqual(second.profile.id, first.profile.id)
        let lastReq = await transport.lastRequest()
        XCTAssertEqual(lastReq?.value(forHTTPHeaderField: "If-None-Match"), "\"etag-v1\"")
    }

    func testProfileManagerRejectsInvalidYAML() async {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("aurelix-profile-invalid-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let paths = AppPaths(applicationSupportDirectory: tempRoot)
        let manager = ProfileManager(paths: paths)

        do {
            _ = try await manager.importLocalYAML("<html>not yaml</html>", name: "Bad")
            XCTFail("Expected invalidYAML error")
        } catch {
            // Expected
        }
    }

    func testSubscriptionPlanIsActiveTreatsTransientReconcileStatesAsActive() {
        func makePlan(
            status: MembershipStatus,
            serviceState: MembershipServiceState?
        ) -> SubscriptionPlan {
            SubscriptionPlan(
                membershipId: "m-1",
                planName: "Pro",
                startsAt: Date().addingTimeInterval(-3600),
                expiresAt: Date().addingTimeInterval(3600),
                monthlyTrafficBytes: 100_000,
                usedTrafficBytes: 0,
                connectionCode: "code",
                status: status,
                serviceState: serviceState
            )
        }

        // Control restart / node reconcile transient states must remain active.
        XCTAssertTrue(makePlan(status: .applied, serviceState: .active).isActive)
        XCTAssertTrue(makePlan(status: .partial, serviceState: .limited).isActive)
        XCTAssertTrue(makePlan(status: .pending, serviceState: .preparing).isActive)

        // Blocked / terminated states must be inactive.
        XCTAssertFalse(makePlan(status: .expired, serviceState: .expired).isActive)
        XCTAssertFalse(makePlan(status: .cancelled, serviceState: .cancelled).isActive)
        XCTAssertFalse(makePlan(status: .quotaExhausted, serviceState: .paused).isActive)
        XCTAssertFalse(makePlan(status: .userDisabled, serviceState: .pausing).isActive)

        // Fallback when serviceState is omitted.
        XCTAssertTrue(makePlan(status: .applied, serviceState: nil).isActive)
        XCTAssertTrue(makePlan(status: .partial, serviceState: nil).isActive)
        XCTAssertTrue(makePlan(status: .pending, serviceState: nil).isActive)
        XCTAssertFalse(makePlan(status: .expired, serviceState: nil).isActive)
        XCTAssertFalse(makePlan(status: .planClosed, serviceState: nil).isActive)
        XCTAssertFalse(makePlan(status: .userDisabled, serviceState: nil).isActive)
        XCTAssertFalse(makePlan(status: .quotaExhausted, serviceState: nil).isActive)
        XCTAssertFalse(makePlan(status: .cancelled, serviceState: nil).isActive)
    }

    func testSubscriptionPlanVisibilityKeepsUnexpiredQuotaExhaustedPlans() {
        func makePlan(
            status: MembershipStatus,
            serviceState: MembershipServiceState?,
            expiresIn: TimeInterval = 3600
        ) -> SubscriptionPlan {
            SubscriptionPlan(
                membershipId: "m-vis",
                planName: "Pro",
                startsAt: Date().addingTimeInterval(-3600),
                expiresAt: Date().addingTimeInterval(expiresIn),
                monthlyTrafficBytes: 100_000,
                usedTrafficBytes: 100_000,
                connectionCode: "code",
                status: status,
                serviceState: serviceState
            )
        }

        // Unexpired quota-exhausted plans stay visible in the plan list even though isActive is false.
        let pausingExhausted = makePlan(status: .quotaExhausted, serviceState: .pausing)
        XCTAssertFalse(pausingExhausted.isActive)
        XCTAssertTrue(pausingExhausted.isQuotaExhausted)
        XCTAssertTrue(pausingExhausted.isVisibleInPlanList)

        let pausedExhausted = makePlan(status: .quotaExhausted, serviceState: .paused)
        XCTAssertFalse(pausedExhausted.isActive)
        XCTAssertTrue(pausedExhausted.isVisibleInPlanList)

        let noServiceStateExhausted = makePlan(status: .quotaExhausted, serviceState: nil)
        XCTAssertTrue(noServiceStateExhausted.isVisibleInPlanList)

        // Expired quota-exhausted or terminated plans are hidden.
        XCTAssertFalse(makePlan(status: .quotaExhausted, serviceState: .paused, expiresIn: -60).isVisibleInPlanList)
        XCTAssertFalse(makePlan(status: .expired, serviceState: .expired).isVisibleInPlanList)
        XCTAssertFalse(makePlan(status: .cancelled, serviceState: .cancelled).isVisibleInPlanList)
        XCTAssertFalse(makePlan(status: .planClosed, serviceState: .paused).isVisibleInPlanList)
        XCTAssertFalse(makePlan(status: .userDisabled, serviceState: .paused).isVisibleInPlanList)

        // Active plans remain visible.
        XCTAssertTrue(makePlan(status: .applied, serviceState: .active).isVisibleInPlanList)
    }

    func testPlanQuotaBreakdownSeparatesBaseQuotaAndClampsGraceOverspill() {
        let thirtyGB: Int64 = 30_000_000_000
        let usedWithOverspill: Int64 = 60_060_000_000

        let exhaustedPlan = SubscriptionPlan(
            membershipId: "m-over",
            planName: "Free Plan",
            startsAt: Date().addingTimeInterval(-3600),
            expiresAt: Date().addingTimeInterval(3600),
            monthlyTrafficBytes: thirtyGB,
            usedTrafficBytes: usedWithOverspill,
            connectionCode: "code",
            status: .quotaExhausted,
            serviceState: .paused
        )

        let depletedPack = TrafficAccountSummary(
            balanceBytes: 0,
            entries: [
                TrafficPackEntry(
                    operationId: "op-30g",
                    deltaBytes: thirtyGB,
                    remainingBytes: 0,
                    createdAt: Date()
                )
            ]
        )

        // 30 GB base + 30 GB depleted pack clamps the 0.06 GB cutoff overspill to exact 60 GB.
        let breakdown = exhaustedPlan.quotaBreakdown(trafficAccount: depletedPack)
        XCTAssertEqual(breakdown?.baseTotalBytes, thirtyGB)
        XCTAssertEqual(breakdown?.baseUsedBytes, thirtyGB)
        XCTAssertEqual(breakdown?.baseRemainingBytes, 0)
        XCTAssertEqual(breakdown?.baseUsageFraction, 1.0)
        XCTAssertEqual(breakdown?.isBaseExhausted, true)
        XCTAssertEqual(breakdown?.trafficPackUsedBytes, thirtyGB)
        XCTAssertEqual(breakdown?.displayTotalUsedBytes, 60_000_000_000)

        let cappedDirs = breakdown!.displayDirections(rawUplink: 8_290_000_000, rawDownlink: 51_770_000_000)
        XCTAssertEqual(cappedDirs.uplink + cappedDirs.downlink, 60_000_000_000)

        // Without any traffic packs, cutoff overspill is clamped to base quota (30 GB).
        let noPackBreakdown = exhaustedPlan.quotaBreakdown(trafficAccount: TrafficAccountSummary(balanceBytes: 0, entries: []))
        XCTAssertEqual(noPackBreakdown?.trafficPackUsedBytes, 0)
        XCTAssertEqual(noPackBreakdown?.displayTotalUsedBytes, thirtyGB)

        // Active overage within a larger traffic pack keeps exact pack consumption.
        let activePlan = SubscriptionPlan(
            membershipId: "m-active-over",
            planName: "Pro Plan",
            startsAt: Date().addingTimeInterval(-3600),
            expiresAt: Date().addingTimeInterval(3600),
            monthlyTrafficBytes: thirtyGB,
            usedTrafficBytes: 45_000_000_000,
            connectionCode: "code",
            status: .applied,
            serviceState: .active
        )
        let activePack = TrafficAccountSummary(
            balanceBytes: 85_000_000_000,
            entries: [
                TrafficPackEntry(
                    operationId: "op-100g",
                    deltaBytes: 100_000_000_000,
                    remainingBytes: 85_000_000_000,
                    createdAt: Date()
                )
            ]
        )
        let activeBreakdown = activePlan.quotaBreakdown(trafficAccount: activePack)
        XCTAssertEqual(activeBreakdown?.baseUsedBytes, thirtyGB)
        XCTAssertEqual(activeBreakdown?.trafficPackUsedBytes, 15_000_000_000)
        XCTAssertEqual(activeBreakdown?.displayTotalUsedBytes, 45_000_000_000)

        let partialPlan = SubscriptionPlan(
            membershipId: "m-partial",
            planName: "Pro Plan",
            startsAt: Date().addingTimeInterval(-3600),
            expiresAt: Date().addingTimeInterval(3600),
            monthlyTrafficBytes: 100_000_000_000,
            usedTrafficBytes: 25_000_000_000,
            connectionCode: "code",
            status: .applied,
            serviceState: .active
        )
        let partial = partialPlan.quotaBreakdown(trafficAccount: activePack)
        XCTAssertEqual(partial?.baseUsedBytes, 25_000_000_000)
        XCTAssertEqual(partial?.baseRemainingBytes, 75_000_000_000)
        XCTAssertEqual(partial?.baseUsageFraction ?? 0, 0.25, accuracy: 0.0001)
        XCTAssertEqual(partial?.isBaseExhausted, false)
        XCTAssertEqual(partial?.trafficPackUsedBytes, 0)
        XCTAssertEqual(partial?.displayTotalUsedBytes, 25_000_000_000)
    }

    func testTrafficAccountSummaryPoolMetrics() {
        let empty = TrafficAccountSummary(balanceBytes: 0, entries: [])
        XCTAssertFalse(empty.hasTrafficPacks)
        XCTAssertEqual(empty.totalBytes, 0)
        XCTAssertEqual(empty.usedBytes, 0)
        XCTAssertEqual(empty.usageFraction, 0)

        let depleted = TrafficAccountSummary(
            balanceBytes: 0,
            entries: [
                TrafficPackEntry(
                    operationId: "op-1",
                    deltaBytes: 30_000_000_000,
                    remainingBytes: 0,
                    createdAt: Date()
                )
            ]
        )
        XCTAssertTrue(depleted.hasTrafficPacks)
        XCTAssertEqual(depleted.totalBytes, 30_000_000_000)
        XCTAssertEqual(depleted.usedBytes, 30_000_000_000)
        XCTAssertEqual(depleted.usageFraction, 1.0)

        let active = TrafficAccountSummary(
            balanceBytes: 70_000_000_000,
            entries: [
                TrafficPackEntry(
                    operationId: "op-1",
                    deltaBytes: 30_000_000_000,
                    remainingBytes: 0,
                    createdAt: Date()
                ),
                TrafficPackEntry(
                    operationId: "op-2",
                    deltaBytes: 100_000_000_000,
                    remainingBytes: 70_000_000_000,
                    createdAt: Date()
                )
            ]
        )
        XCTAssertTrue(active.hasTrafficPacks)
        XCTAssertEqual(active.totalBytes, 130_000_000_000)
        XCTAssertEqual(active.usedBytes, 60_000_000_000)
        XCTAssertEqual(active.usageFraction, 60.0 / 130.0, accuracy: 0.0001)
    }

    func testLiveAPIFetchTrafficUsageEntriesPaginatesAndStopsBeforeEarliestPeriod() async throws {
        let transport = MockHTTPTransport { request in
            let url = try XCTUnwrap(request.url)
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let query = Dictionary(uniqueKeysWithValues: items.compactMap { item in
                item.value.map { (item.name, $0) }
            })
            XCTAssertEqual(query["kind"], "usage")

            let body: String
            if query["before"] == nil {
                body = """
                {
                  "balanceBytes": "0",
                  "revision": 12,
                  "hasMore": true,
                  "entries": [
                    {
                      "operationId": "op-12",
                      "revision": 12,
                      "kind": "usage",
                      "deltaBytes": "-10000000000",
                      "remainingBytes": null,
                      "membershipId": "m-1",
                      "period": "2026-12",
                      "createdAt": "2026-12-20T10:00:00.000Z"
                    },
                    {
                      "operationId": "op-11",
                      "revision": 11,
                      "kind": "usage",
                      "deltaBytes": "-20000000000",
                      "remainingBytes": null,
                      "membershipId": "m-1",
                      "period": "2026-12",
                      "createdAt": "2026-12-18T10:00:00.000Z"
                    }
                  ]
                }
                """
            } else {
                XCTAssertEqual(query["before"], "11")
                XCTAssertEqual(query["revision"], "12")
                body = """
                {
                  "balanceBytes": "0",
                  "revision": 12,
                  "hasMore": true,
                  "entries": [
                    {
                      "operationId": "op-9",
                      "revision": 9,
                      "kind": "usage",
                      "deltaBytes": "-5000000000",
                      "remainingBytes": null,
                      "membershipId": "m-2",
                      "period": "2026-12",
                      "createdAt": "2026-12-10T10:00:00.000Z"
                    },
                    {
                      "operationId": "op-5",
                      "revision": 5,
                      "kind": "usage",
                      "deltaBytes": "-15000000000",
                      "remainingBytes": null,
                      "membershipId": "m-1",
                      "period": "2026-11",
                      "createdAt": "2026-11-28T10:00:00.000Z"
                    }
                  ]
                }
                """
            }

            let response = HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/json"]
            )!
            return (Data(body.utf8), response)
        }

        let api = LiveAurelixAPI(transport: transport)
        let entries = try await api.fetchTrafficUsageEntries(
            accessToken: "token",
            earliestPeriod: "2026-12"
        )
        let unwrapped = try XCTUnwrap(entries)
        // Stopped after page 2 because page 2 crossed into "2026-11" < "2026-12".
        let reqCount = await transport.requestCount()
        XCTAssertEqual(reqCount, 2)
        XCTAssertEqual(unwrapped.count, 4)

        let decTotals = TrafficUsageEntry.debitedBytesByMembership(
            from: unwrapped,
            periodsByMembership: ["m-1": "2026-12", "m-2": "2026-12"]
        )
        XCTAssertEqual(decTotals["m-1"], 30_000_000_000)
        XCTAssertEqual(decTotals["m-2"], 5_000_000_000)

        // Next month ("2027-01") has zero debits even though historical packs were consumed in Dec.
        let janTotals = TrafficUsageEntry.debitedBytesByMembership(
            from: unwrapped,
            periodsByMembership: ["m-1": "2027-01"]
        )
        XCTAssertEqual(janTotals["m-1"] ?? 0, 0)
    }

    func testLiveAPIFetchTrafficUsageEntriesReturnsNilOn404() async throws {
        let transport = MockHTTPTransport { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 404,
                httpVersion: "HTTP/1.1",
                headerFields: nil
            )!
            return (Data(), response)
        }

        let api = LiveAurelixAPI(transport: transport)
        let entries = try await api.fetchTrafficUsageEntries(
            accessToken: "token",
            earliestPeriod: "2027-01"
        )
        XCTAssertNil(entries)
    }

    func testCrossMonthRolloverDoesNotLeakPreviousMonthTrafficPackUsage() {
        let thirtyGB: Int64 = 30_000_000_000
        let janPlanWithGraceOverspill = SubscriptionPlan(
            membershipId: "m-1",
            planName: "Free Plan",
            startsAt: Date().addingTimeInterval(-3600),
            expiresAt: Date().addingTimeInterval(3600),
            monthlyTrafficBytes: thirtyGB,
            usedTrafficBytes: 30_060_000_000,
            connectionCode: "code",
            status: .quotaExhausted,
            serviceState: .paused
        )

        // Historical 30 GB traffic pack depleted in December 2026.
        let historicalDepletedPack = TrafficAccountSummary(
            balanceBytes: 0,
            entries: [
                TrafficPackEntry(
                    operationId: "op-dec",
                    deltaBytes: thirtyGB,
                    remainingBytes: 0,
                    createdAt: Date().addingTimeInterval(-30 * 24 * 3600)
                )
            ]
        )

        // With exact January usage ledger reporting 0 debited bytes, the 0.06 GB cutoff
        // overspill is NOT misattributed to December's depleted traffic pack.
        let janBreakdown = janPlanWithGraceOverspill.quotaBreakdown(
            trafficPackDebitedBytes: 0,
            trafficAccount: historicalDepletedPack
        )
        XCTAssertEqual(janBreakdown?.baseUsedBytes, thirtyGB)
        XCTAssertEqual(janBreakdown?.trafficPackUsedBytes, 0)
        XCTAssertEqual(janBreakdown?.displayTotalUsedBytes, thirtyGB)
    }

    // MARK: - KeychainStore Service Isolation & 401 Refresh Matching

    func testKeychainStoreIsolatesDevAndDebugFromProductionService() {
        XCTAssertEqual(
            KeychainStore.resolveService(executableName: "Aurelix", bundleName: "Aurelix", isDebug: false),
            "link.aurelixes.macos"
        )
        XCTAssertEqual(
            KeychainStore.resolveService(executableName: "Aurelix-Dev", bundleName: "Aurelix-Dev", isDebug: false),
            "link.aurelixes.macos.dev"
        )
        XCTAssertEqual(
            KeychainStore.resolveService(executableName: "Aurelix", bundleName: "Aurelix-Dev", isDebug: false),
            "link.aurelixes.macos.dev"
        )
        XCTAssertEqual(
            KeychainStore.resolveService(executableName: "Aurelix", bundleName: "Aurelix", isDebug: true),
            "link.aurelixes.macos.dev"
        )
    }

    func testAuthSessionManagerRefreshIfMatchingRotatesOnceAndReusesRotatedToken() async throws {
        let keychain = InMemoryKeychainStore()
        let hwidProvider = HWIDProvider(platformUUIDReader: { "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE" })
        let validUnexpiredTokens = AuthTokens(
            accessToken: "acc_stale_on_server",
            refreshToken: "ref_initial",
            expiresAt: Date().addingTimeInterval(900)
        )
        try keychain.saveCodable(validUnexpiredTokens, forKey: "auth.tokens")

        let api = CountingRefreshAPI()
        let manager = AuthSessionManager(api: api, keychain: keychain, hwidProvider: hwidProvider)

        // Two concurrent 401 recoveries for the same rejected token coalesce into one refresh.
        async let r1 = manager.refreshAccessTokenIfMatching("acc_stale_on_server")
        async let r2 = manager.refreshAccessTokenIfMatching("acc_stale_on_server")
        let concurrentResults = try await [r1, r2]

        // A late 401 for the already-replaced token returns the rotated token without a second refresh.
        let lateResult = try await manager.refreshAccessTokenIfMatching("acc_stale_on_server")

        let callCount = await api.refreshCallCount
        XCTAssertEqual(callCount, 1)
        XCTAssertEqual(concurrentResults, ["acc_rotated_1", "acc_rotated_1"])
        XCTAssertEqual(lateResult, "acc_rotated_1")
    }
}
