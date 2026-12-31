import AppState
import AurelixService
import AurelixShared
import Foundation
import XCTest

private actor ControlledSessionAPI: AurelixAPIProtocol {
    nonisolated let baseURL = URL(string: "https://portal.aurelixes.com")!

    var validAccessToken = "acc_v1"
    var nextRefreshResult: Result<AuthTokens, Error> = .success(
        AuthTokens(
            accessToken: "acc_v2",
            refreshToken: "ref_v2",
            expiresAt: Date().addingTimeInterval(900)
        )
    )
    var transientAccountError: Error?
    private(set) var refreshCount = 0
    private(set) var accountFetchTokens: [String] = []

    func setValidAccessToken(_ token: String) {
        validAccessToken = token
    }

    func setNextRefreshResult(_ result: Result<AuthTokens, Error>) {
        nextRefreshResult = result
    }

    func setTransientAccountError(_ error: Error?) {
        transientAccountError = error
    }

    func loginWithPassword(email: String, password: String, device: DeviceMetadata) async throws -> AuthTokens {
        AuthTokens(accessToken: validAccessToken, refreshToken: "ref_v1", expiresAt: Date().addingTimeInterval(900))
    }

    func exchangeOAuthCode(code: String, codeVerifier: String, redirectURI: String, device: DeviceMetadata) async throws -> AuthTokens {
        AuthTokens(accessToken: validAccessToken, refreshToken: "ref_v1", expiresAt: Date().addingTimeInterval(900))
    }

    func loginWithApple(identityToken: String, authorizationCode: String?, device: DeviceMetadata) async throws -> AuthTokens {
        AuthTokens(accessToken: validAccessToken, refreshToken: "ref_v1", expiresAt: Date().addingTimeInterval(900))
    }

    func refreshTokens(refreshToken: String, hwid: String) async throws -> AuthTokens {
        refreshCount += 1
        let tokens = try nextRefreshResult.get()
        validAccessToken = tokens.accessToken
        return tokens
    }

    func logout(accessToken: String?, refreshToken: String?, hwid: String) async throws {}

    func fetchAccountSummary(accessToken: String) async throws -> AccountSummary {
        accountFetchTokens.append(accessToken)
        if let transientAccountError {
            throw transientAccountError
        }
        guard accessToken == validAccessToken else {
            throw AurelixServiceError.unauthorized("Access token rejected")
        }
        return AccountSummary(
            user: UserProfile(id: "usr_1", email: "user@example.com", status: "active"),
            subscription: nil,
            memberships: [],
            deviceLimit: 3
        )
    }

    func fetchTrafficAccount(accessToken: String) async throws -> TrafficAccountSummary? {
        nil
    }

    func fetchTrafficUsageEntries(accessToken: String, earliestPeriod: String?) async throws -> [TrafficUsageEntry]? {
        []
    }

    func fetchDevices(accessToken: String) async throws -> [ClientDevice] {
        guard accessToken == validAccessToken else {
            throw AurelixServiceError.unauthorized("Access token rejected")
        }
        return []
    }

    func bindDevice(membershipId: String, device: DeviceMetadata, accessToken: String) async throws -> ClientDevice {
        guard accessToken == validAccessToken else {
            throw AurelixServiceError.unauthorized("Access token rejected")
        }
        return ClientDevice(
            id: "dev_1",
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

    private(set) var revokedDeviceIds: [String] = []

    func revokeDevice(deviceId: String, accessToken: String) async throws {
        guard accessToken == validAccessToken else {
            throw AurelixServiceError.unauthorized("Access token rejected")
        }
        revokedDeviceIds.append(deviceId)
    }

    func fetchSubscription(membershipId: String, accessToken: String, ifNoneMatch: String?) async throws -> SubscriptionFetchResult {
        guard accessToken == validAccessToken else {
            throw AurelixServiceError.unauthorized("Access token rejected")
        }
        return .notModified(etag: ifNoneMatch)
    }

    func fetchDirectSubscription(url: URL, ifNoneMatch: String?) async throws -> SubscriptionFetchResult {
        .notModified(etag: ifNoneMatch)
    }
}

@MainActor
final class AccountStoreSessionTests: XCTestCase {
    private func makeTempPaths() -> AppPaths {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("aurelix-account-tests-\(UUID().uuidString)", isDirectory: true)
        return AppPaths(applicationSupportDirectory: root)
    }

    func testRefreshAccountRetriesOnceOn401WithoutInvalidatingSession() async throws {
        let paths = makeTempPaths()
        defer { try? FileManager.default.removeItem(at: paths.applicationSupportDirectory) }

        let keychain = InMemoryKeychainStore()
        let hwid = HWIDProvider(platformUUIDReader: { "11111111-2222-3333-4444-555555555555" })
        let api = ControlledSessionAPI()
        let store = AccountStore(
            paths: paths,
            serverURL: api.baseURL,
            keychain: keychain,
            hwidProvider: hwid,
            api: api
        )

        var invalidatedCount = 0
        store.onSessionInvalidated = {
            invalidatedCount += 1
        }

        await store.signInWithPassword(email: "user@example.com", password: "pw")
        XCTAssertTrue(store.isAuthenticated)

        // Simulate server rejecting the locally-unexpired acc_v1 while refresh token is still valid.
        await api.setValidAccessToken("acc_server_rotated")

        let ok = await store.refreshAccountAndDevices(silent: true)
        XCTAssertTrue(ok)
        XCTAssertTrue(store.isAuthenticated)
        XCTAssertEqual(invalidatedCount, 0)
        let refreshes = await api.refreshCount
        XCTAssertEqual(refreshes, 1)
    }

    func testSilentRefreshUnauthorizedInvalidatesSessionClearsKeychainAndFiresCallback() async throws {
        let paths = makeTempPaths()
        defer { try? FileManager.default.removeItem(at: paths.applicationSupportDirectory) }

        let keychain = InMemoryKeychainStore()
        let hwid = HWIDProvider(platformUUIDReader: { "11111111-2222-3333-4444-555555555555" })
        let api = ControlledSessionAPI()
        let store = AccountStore(
            paths: paths,
            serverURL: api.baseURL,
            keychain: keychain,
            hwidProvider: hwid,
            api: api
        )

        var invalidatedCount = 0
        store.onSessionInvalidated = {
            invalidatedCount += 1
        }

        await store.signInWithPassword(email: "user@example.com", password: "pw")
        XCTAssertTrue(store.isAuthenticated)
        XCTAssertNotNil(try keychain.loadData(forKey: "auth.tokens.portal.aurelixes.com"))

        // Simulate session family revoked remotely: both access token and refresh return 401.
        await api.setValidAccessToken("revoked")
        await api.setNextRefreshResult(.failure(AurelixServiceError.unauthorized("Refresh token is revoked or expired")))

        let ok = await store.refreshAccountAndDevices(silent: true)
        XCTAssertFalse(ok)
        XCTAssertFalse(store.isAuthenticated)
        XCTAssertNil(store.accountSummary)
        XCTAssertNil(store.monthlyTrafficPackDebits)
        XCTAssertTrue(store.devices.isEmpty)
        XCTAssertEqual(invalidatedCount, 1)
        XCTAssertNil(try keychain.loadData(forKey: "auth.tokens.portal.aurelixes.com"))
    }

    func testSilentRefreshIgnoresTransient502WithoutInvalidatingSession() async throws {
        let paths = makeTempPaths()
        defer { try? FileManager.default.removeItem(at: paths.applicationSupportDirectory) }

        let keychain = InMemoryKeychainStore()
        let hwid = HWIDProvider(platformUUIDReader: { "11111111-2222-3333-4444-555555555555" })
        let api = ControlledSessionAPI()
        let store = AccountStore(
            paths: paths,
            serverURL: api.baseURL,
            keychain: keychain,
            hwidProvider: hwid,
            api: api
        )

        var invalidatedCount = 0
        store.onSessionInvalidated = {
            invalidatedCount += 1
        }

        await store.signInWithPassword(email: "user@example.com", password: "pw")
        XCTAssertTrue(store.isAuthenticated)

        await api.setTransientAccountError(
            AurelixServiceError.httpError(statusCode: 502, code: nil, message: "Bad Gateway")
        )

        let ok = await store.refreshAccountAndDevices(silent: true)
        XCTAssertFalse(ok)
        XCTAssertTrue(store.isAuthenticated)
        XCTAssertEqual(invalidatedCount, 0)
        XCTAssertNotNil(try keychain.loadData(forKey: "auth.tokens.portal.aurelixes.com"))
    }

    func testRevokeDeviceIgnoresNonCurrentDevice() async throws {
        let paths = makeTempPaths()
        defer { try? FileManager.default.removeItem(at: paths.applicationSupportDirectory) }

        let keychain = InMemoryKeychainStore()
        let hwid = HWIDProvider(platformUUIDReader: { "11111111-2222-3333-4444-555555555555" })
        let api = ControlledSessionAPI()
        let store = AccountStore(
            paths: paths,
            serverURL: api.baseURL,
            keychain: keychain,
            hwidProvider: hwid,
            api: api
        )

        await store.signInWithPassword(email: "user@example.com", password: "pw")
        XCTAssertTrue(store.isAuthenticated)

        let otherDevice = ClientDevice(
            id: "dev_other",
            membershipId: "mem_1",
            hwid: "other-hwid",
            deviceName: "Other Mac",
            osVersion: "15.0",
            arch: .arm64,
            appVersion: "0.1.11",
            lastSeenAt: Date(),
            createdAt: Date(),
            isCurrent: false
        )
        await store.revokeDevice(otherDevice)
        var revoked = await api.revokedDeviceIds
        XCTAssertTrue(revoked.isEmpty)

        let currentDevice = ClientDevice(
            id: "dev_current",
            membershipId: "mem_1",
            hwid: "current-hwid",
            deviceName: "This Mac",
            osVersion: "15.0",
            arch: .arm64,
            appVersion: "0.1.11",
            lastSeenAt: Date(),
            createdAt: Date(),
            isCurrent: true
        )
        await store.revokeDevice(currentDevice)
        revoked = await api.revokedDeviceIds
        XCTAssertEqual(revoked, ["dev_current"])
    }
}
