import AurelixService
import AurelixShared
import Foundation

@MainActor
public final class AccountStore: ObservableObject {
    public let serverURL: URL
    public var serverURLString: String { serverURL.absoluteString }

    @Published public private(set) var isRestoringSession = true
    @Published public private(set) var isAuthenticated = false
    @Published public private(set) var isBusy = false
    @Published public private(set) var accountSummary: AccountSummary?
    @Published public private(set) var trafficAccount: TrafficAccountSummary?
    /// Exact traffic pack bytes debited per membership in its current billing period
    /// (`GET /v1/client/traffic?kind=usage`), or `nil` when unavailable.
    @Published public private(set) var monthlyTrafficPackDebits: [String: Int64]?
    @Published public private(set) var devices: [ClientDevice] = []
    @Published public private(set) var deviceMetadata: DeviceMetadata?
    @Published public private(set) var profiles: [StoredProfile] = []
    @Published public private(set) var activeProfile: StoredProfile?
    @Published public private(set) var upgradeRequiredMessage: String?
    @Published public private(set) var lastErrorNotice: AppNotice? {
        didSet {
            errorDismissTask?.cancel()
            guard let notice = lastErrorNotice else { return }
            errorDismissTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(5))
                guard !Task.isCancelled else { return }
                if self?.lastErrorNotice == notice {
                    self?.lastErrorNotice = nil
                }
            }
        }
    }

    public let profileManager: ProfileManager

    /// Invoked whenever a profile is updated or switched so `AppStore` can rebuild
    /// `config.runtime.yaml` and hot-reload Mihomo (`PUT /configs?force=true`).
    public var onProfileActivated: (@MainActor (_ profile: StoredProfile, _ contentChanged: Bool) async -> Void)?

    /// Invoked whenever an authenticated session is invalidated (`unauthorized` / `tokenReuseDetected`)
    /// so `AppStore` can safely tear down System Proxy / TUN and stop Mihomo.
    public var onSessionInvalidated: (@MainActor () async -> Void)?

    private let keychain: KeychainStoreProtocol
    private let hwidProvider: HWIDProviding
    private let api: AurelixAPIProtocol
    private let authManager: AuthSessionManager
    private let oauthRunner = OAuthWebAuthSessionRunner()
    private var hourlySyncTask: Task<Void, Never>?
    private var errorDismissTask: Task<Void, Never>?
    public private(set) var lastAccountRefreshAt: Date?

    /// Automatic subscription refresh interval.
    public static let autoSyncIntervalSeconds: TimeInterval = AppDefaults.Timing.subscriptionAutoSyncIntervalSeconds

    public init(
        paths: AppPaths = .default,
        serverURL: URL = AurelixContractConstants.resolveAPIBaseURL(),
        keychain: KeychainStoreProtocol = KeychainStore(),
        hwidProvider: HWIDProviding = HWIDProvider(),
        api: AurelixAPIProtocol? = nil
    ) {
        self.profileManager = ProfileManager(paths: paths)
        self.serverURL = serverURL
        self.keychain = keychain
        self.hwidProvider = hwidProvider

        let resolvedAPI = api ?? LiveAurelixAPI(baseURL: serverURL)
        self.api = resolvedAPI
        self.authManager = AuthSessionManager(
            api: resolvedAPI,
            keychain: keychain,
            hwidProvider: hwidProvider,
            tokensKeychainKey: Self.keychainKey(for: serverURL)
        )
    }

    public func dismissError() {
        lastErrorNotice = nil
    }

    public func bootstrap() async {
        deviceMetadata = try? hwidProvider.deviceMetadata()
        await refreshProfileList()

        let hasRestoredSession: Bool
        do {
            hasRestoredSession = (try await authManager.restoreSession()) != nil
        } catch {
            hasRestoredSession = false
            lastErrorNotice = AppNoticeMapper.map(error)
        }

        if hasRestoredSession {
            isAuthenticated = true
            isRestoringSession = false
            await refreshAccountAndDevices()
            await syncPrimaryIfNeeded()
            startHourlyAutoSync()
        } else {
            isRestoringSession = false
        }
    }

    public func signInWithPassword(email: String, password: String) async {
        await performAuthAction {
            _ = try await self.authManager.loginWithPassword(email: email, password: password)
            self.isAuthenticated = true
            await self.refreshAccountAndDevices()
            await self.syncPrimaryIfNeeded()
            self.startHourlyAutoSync()
        }
    }

    public func signInWithOAuth(provider: OAuthProvider = .web) async {
        await performAuthAction {
            let (authorizeURL, pkce) = try await self.authManager.prepareOAuthAuthorization(provider: provider)
            let callbackURL = try await self.oauthRunner.authenticate(url: authorizeURL)
            _ = try await self.authManager.completeOAuthCallback(url: callbackURL, expectedPKCE: pkce)
            self.isAuthenticated = true
            await self.refreshAccountAndDevices()
            await self.syncPrimaryIfNeeded()
            self.startHourlyAutoSync()
        }
    }

    public func handleDeepLink(_ url: URL) async {
        guard url.scheme?.lowercased() == AurelixContractConstants.callbackScheme else { return }
        await performAuthAction {
            _ = try await self.authManager.completeOAuthCallback(url: url)
            self.isAuthenticated = true
            await self.refreshAccountAndDevices()
            await self.syncPrimaryIfNeeded()
            self.startHourlyAutoSync()
        }
    }

    public func signOut() async {
        stopHourlyAutoSync()
        isBusy = true
        defer { isBusy = false }
        await authManager.logout()
        invalidateLocalSessionState()
        lastErrorNotice = nil
    }

    @discardableResult
    public func refreshAccountAndDevices(silent: Bool = false) async -> Bool {
        guard isAuthenticated else { return false }
        if !silent {
            lastErrorNotice = nil
        }
        do {
            let (summary, deviceList, token) = try await withAuthorizedToken { token in
                async let summaryTask = self.api.fetchAccountSummary(accessToken: token)
                async let devicesTask = self.api.fetchDevices(accessToken: token)
                let (summary, deviceList) = try await (summaryTask, devicesTask)
                return (summary, deviceList, token)
            }
            accountSummary = summary
            devices = deviceList
            lastAccountRefreshAt = Date()

            if let embeddedTraffic = summary.traffic {
                trafficAccount = embeddedTraffic
            } else {
                trafficAccount = try? await api.fetchTrafficAccount(accessToken: token)
            }

            let overagePeriodsByMembership = Self.overagePeriodsByMembership(for: summary.memberships)
            if overagePeriodsByMembership.isEmpty {
                monthlyTrafficPackDebits = [:]
            } else if let usageEntries = try? await api.fetchTrafficUsageEntries(
                accessToken: token,
                earliestPeriod: overagePeriodsByMembership.values.min()
            ) {
                monthlyTrafficPackDebits = TrafficUsageEntry.debitedBytesByMembership(
                    from: usageEntries,
                    periodsByMembership: overagePeriodsByMembership
                )
            } else {
                monthlyTrafficPackDebits = nil
            }
            return true
        } catch {
            if silent {
                // Only surface hard session/upgrade errors during silent background checks;
                // ignore transient network glitches so we never falsely disconnect the user.
                if let svcErr = error as? AurelixServiceError {
                    switch svcErr {
                    case .clientUpgradeRequired, .unauthorized, .tokenReuseDetected:
                        await handleServiceError(svcErr)
                    default:
                        break
                    }
                }
            } else {
                await handleServiceError(error)
            }
            return false
        }
    }

    /// Exact traffic pack bytes debited for `membershipId` in its current billing period,
    /// or `nil` when the usage ledger has not been loaded / is unavailable.
    public func currentMonthTrafficPackDebitedBytes(for membershipId: String) -> Int64? {
        guard let debits = monthlyTrafficPackDebits else { return nil }
        return debits[membershipId] ?? 0
    }

    private static func overagePeriodsByMembership(
        for memberships: [SubscriptionPlan],
        now: Date = Date()
    ) -> [String: String] {
        var result: [String: String] = [:]
        lazy var fallbackPeriod: String = {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(secondsFromGMT: 0)!
            let comps = calendar.dateComponents([.year, .month], from: now)
            return String(format: "%04d-%02d", comps.year ?? 1970, comps.month ?? 1)
        }()
        for plan in memberships {
            guard let monthly = plan.monthlyTrafficBytes, monthly > 0 else { continue }
            let rawUsed = plan.usedTrafficBytes ?? plan.usage?.billedTotalBytes ?? 0
            guard rawUsed > monthly else { continue }
            let period = (plan.usage?.period.isEmpty == false) ? plan.usage!.period : fallbackPeriod
            result[plan.membershipId] = period
        }
        return result
    }

    /// Returns the currently synced active membership, falling back to the primary active membership.
    public var activeMembershipPlan: SubscriptionPlan? {
        let activePlans = (accountSummary?.memberships ?? []).filter(\.isActive)
        if case .membership(let activeID) = activeProfile?.source,
           let matched = activePlans.first(where: { $0.membershipId == activeID }) {
            return matched
        }
        return activePlans.first
    }

    /// Returns bound devices strictly scoped to a specific membership.
    /// Legacy account-level records (`membershipId == nil`) are excluded so a remote
    /// per-plan device kick is never masked by an older login-level record.
    public func devices(for membershipId: String) -> [ClientDevice] {
        devices.filter { $0.membershipId == membershipId }
    }

    /// Returns localized plan name for a membership ID if present in `accountSummary`.
    public func planName(for membershipId: String?, isChinese: Bool) -> String? {
        guard let membershipId,
              let plan = accountSummary?.memberships.first(where: { $0.membershipId == membershipId }) else {
            return nil
        }
        if !isChinese, let en = plan.planNameEn, !en.isEmpty {
            return en
        }
        return plan.planName
    }

    /// Binds this Mac's HWID to `membershipId` via `POST /v1/client/devices` (idempotent if already bound).
    @discardableResult
    public func bindCurrentDevice(to membershipId: String) async throws -> ClientDevice {
        let meta = try deviceMetadata ?? hwidProvider.deviceMetadata()
        deviceMetadata = meta
        do {
            let bound = try await withAuthorizedToken { token in
                try await self.api.bindDevice(
                    membershipId: membershipId,
                    device: meta,
                    accessToken: token
                )
            }
            // Deduplicate both by record ID and by (hwid, membershipId) so a remotely kicked
            // old record is never left alongside the newly bound record.
            devices.removeAll { existing in
                existing.id == bound.id
                    || (existing.hwid == bound.hwid && existing.membershipId == bound.membershipId)
            }
            devices.insert(bound, at: 0)
            return bound
        } catch let error as AurelixServiceError where Self.isSessionInvalidationError(error) {
            await handleServiceError(error)
            throw error
        }
    }

    /// Unbinds the current device slot without revoking the user's login session.
    /// Unbinding devices other than the current Mac is disallowed in the client.
    public func revokeDevice(_ device: ClientDevice) async {
        guard isAuthenticated, device.isCurrent else { return }
        lastErrorNotice = nil
        do {
            try await withAuthorizedToken { token in
                try await self.api.revokeDevice(deviceId: device.id, accessToken: token)
            }
            devices.removeAll { $0.id == device.id }
            _ = await refreshAccountAndDevices(silent: true)
        } catch AurelixServiceError.httpError(let statusCode, let code, _)
            where statusCode == 404 || code == "DEVICE_NOT_FOUND" {
            // Idempotent: device was already unbound remotely.
            devices.removeAll { $0.id == device.id }
            _ = await refreshAccountAndDevices(silent: true)
        } catch {
            await handleServiceError(error)
        }
    }

    public func syncPrimaryMembershipSubscription(forceRefresh: Bool = false) async {
        guard isAuthenticated else {
            lastErrorNotice = .signInRequiredToSync
            return
        }
        guard let membership = accountSummary?.primaryMembership else {
            lastErrorNotice = .noActiveMembershipToSync
            return
        }
        await syncMembershipSubscription(membership, forceRefresh: forceRefresh)
    }

    public func syncMembershipSubscription(_ membership: SubscriptionPlan, forceRefresh: Bool = false) async {
        guard isAuthenticated else {
            lastErrorNotice = .signInRequiredToSync
            return
        }

        isBusy = true
        lastErrorNotice = nil
        defer { isBusy = false }

        do {
            let outcome = try await withAuthorizedToken { token in
                try await self.profileManager.syncMembershipSubscription(
                    membershipId: membership.membershipId,
                    planName: membership.planName,
                    accessToken: token,
                    api: self.api,
                    forceRefresh: forceRefresh
                )
            }
            await refreshProfileList()
            await onProfileActivated?(outcome.profile, outcome.didChangeContent)
        } catch {
            await handleServiceError(error)
        }
    }

    public func importSubscriptionURL(_ urlString: String, forceRefresh: Bool = false) async {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            lastErrorNotice = .invalidURL(trimmed)
            return
        }

        isBusy = true
        lastErrorNotice = nil
        defer { isBusy = false }

        do {
            let outcome = try await profileManager.syncDirectSubscription(
                url: url,
                api: api,
                forceRefresh: forceRefresh
            )
            await refreshProfileList()
            await onProfileActivated?(outcome.profile, outcome.didChangeContent)
        } catch {
            await handleServiceError(error)
        }
    }

    public func importLocalYAML(_ yaml: String, name: String) async {
        isBusy = true
        lastErrorNotice = nil
        defer { isBusy = false }

        do {
            let profile = try await profileManager.importLocalYAML(yaml, name: name)
            await refreshProfileList()
            await onProfileActivated?(profile, true)
        } catch {
            lastErrorNotice = AppNoticeMapper.map(error)
        }
    }

    public func activateProfile(_ profile: StoredProfile) async {
        lastErrorNotice = nil
        do {
            let activated = try await profileManager.setActiveProfile(id: profile.id)
            await refreshProfileList()
            await onProfileActivated?(activated, true)
        } catch {
            lastErrorNotice = AppNoticeMapper.map(error)
        }
    }

    public func deleteProfile(_ profile: StoredProfile) async {
        lastErrorNotice = nil
        do {
            try await profileManager.deleteProfile(id: profile.id)
            await refreshProfileList()
        } catch {
            lastErrorNotice = AppNoticeMapper.map(error)
        }
    }

    public func refreshProfileList() async {
        profiles = await profileManager.listProfiles()
        activeProfile = await profileManager.activeProfile()
    }

    // MARK: - Hourly Auto-Sync

    private func startHourlyAutoSync() {
        stopHourlyAutoSync()
        let intervalNanoseconds = UInt64(Self.autoSyncIntervalSeconds * 1_000_000_000)
        hourlySyncTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: intervalNanoseconds)
                guard !Task.isCancelled, let self, self.isAuthenticated else { break }
                await self.refreshAccountAndDevices()
                await self.syncPrimaryMembershipSubscription(forceRefresh: false)
            }
        }
    }

    private func stopHourlyAutoSync() {
        hourlySyncTask?.cancel()
        hourlySyncTask = nil
    }

    private func syncPrimaryIfNeeded() async {
        guard isAuthenticated,
              let primary = accountSummary?.primaryMembership,
              primary.isActive else {
            return
        }

        if let active = activeProfile,
           case .membership(let id) = active.source,
           id == primary.membershipId,
           Date().timeIntervalSince(active.lastCheckedAt) < Self.autoSyncIntervalSeconds {
            return
        }

        await syncMembershipSubscription(primary, forceRefresh: false)
    }

    // MARK: - Internals

    private func performAuthAction(_ action: () async throws -> Void) async {
        isBusy = true
        lastErrorNotice = nil
        upgradeRequiredMessage = nil
        defer { isBusy = false }

        do {
            try await action()
        } catch {
            await handleServiceError(error)
        }
    }

    /// Executes an authenticated API operation with a single-flight 401 retry:
    /// if the endpoint rejects the current access token with `.unauthorized`, refreshes once
    /// (only when the rejected token still matches the cached token) and retries the operation.
    private func withAuthorizedToken<T: Sendable>(
        _ operation: @MainActor (String) async throws -> T
    ) async throws -> T {
        let token = try await authManager.validAccessToken()
        do {
            return try await operation(token)
        } catch AurelixServiceError.unauthorized {
            let refreshedToken = try await authManager.refreshAccessTokenIfMatching(token)
            return try await operation(refreshedToken)
        }
    }

    private static func isSessionInvalidationError(_ error: AurelixServiceError) -> Bool {
        switch error {
        case .tokenReuseDetected, .unauthorized:
            return true
        default:
            return false
        }
    }

    private func invalidateLocalSessionState() {
        stopHourlyAutoSync()
        isAuthenticated = false
        accountSummary = nil
        trafficAccount = nil
        monthlyTrafficPackDebits = nil
        devices = []
    }

    private func handleServiceError(_ error: Error) async {
        if let serviceError = error as? AurelixServiceError {
            switch serviceError {
            case .clientUpgradeRequired(let message):
                upgradeRequiredMessage = message
                return
            case .tokenReuseDetected, .unauthorized:
                let wasAuthenticated = isAuthenticated
                invalidateLocalSessionState()
                lastErrorNotice = AppNoticeMapper.map(serviceError)
                // Run cleanup & AppStore proxy/TUN teardown in an uncancelled MainActor task
                // so cancelling connectionGuardTask never interrupts proxy restoration.
                await Task { @MainActor [weak self] in
                    await self?.authManager.clearLocalSession()
                    if wasAuthenticated {
                        await self?.onSessionInvalidated?()
                    }
                }.value
                return
            case .cancelled:
                return
            default:
                break
            }
        }
        lastErrorNotice = AppNoticeMapper.map(error)
    }

    private static func keychainKey(for url: URL) -> String {
        let host = url.host?.lowercased() ?? "default"
        let port = url.port.map { ":\($0)" } ?? ""
        return "auth.tokens.\(host)\(port)"
    }
}
