import AurelixService
import AurelixShared
import Foundation

@MainActor
public final class AccountStore: ObservableObject {
    public let serverURL: URL
    public var serverURLString: String { serverURL.absoluteString }

    @Published public private(set) var isAuthenticated = false
    @Published public private(set) var isBusy = false
    @Published public private(set) var accountSummary: AccountSummary?
    @Published public private(set) var devices: [ClientDevice] = []
    @Published public private(set) var deviceMetadata: DeviceMetadata?
    @Published public private(set) var profiles: [StoredProfile] = []
    @Published public private(set) var activeProfile: StoredProfile?
    @Published public private(set) var upgradeRequiredMessage: String?
    @Published public private(set) var lastErrorMessage: String?

    public let profileManager: ProfileManager

    /// Invoked whenever a profile is updated or switched so `AppStore` can rebuild
    /// `config.runtime.yaml` and hot-reload Mihomo (`PUT /configs?force=true`).
    public var onProfileActivated: (@MainActor (_ profile: StoredProfile, _ contentChanged: Bool) async -> Void)?

    private let keychain: KeychainStoreProtocol
    private let hwidProvider: HWIDProviding
    private let api: AurelixAPIProtocol
    private let authManager: AuthSessionManager
    private let oauthRunner = OAuthWebAuthSessionRunner()

    public init(
        paths: AppPaths = .default,
        serverURL: URL = AurelixContractConstants.resolveAPIBaseURL(),
        keychain: KeychainStoreProtocol = KeychainStore(),
        hwidProvider: HWIDProviding = HWIDProvider()
    ) {
        self.profileManager = ProfileManager(paths: paths)
        self.serverURL = serverURL
        self.keychain = keychain
        self.hwidProvider = hwidProvider

        let liveAPI = LiveAurelixAPI(baseURL: serverURL)
        self.api = liveAPI
        self.authManager = AuthSessionManager(
            api: liveAPI,
            keychain: keychain,
            hwidProvider: hwidProvider,
            tokensKeychainKey: Self.keychainKey(for: serverURL)
        )
    }

    public func bootstrap() async {
        deviceMetadata = try? hwidProvider.deviceMetadata()
        await refreshProfileList()

        do {
            if try await authManager.restoreSession() != nil {
                isAuthenticated = true
                await refreshAccountAndDevices()
            }
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    public func signInWithPassword(email: String, password: String) async {
        await performAuthAction {
            _ = try await self.authManager.loginWithPassword(email: email, password: password)
            self.isAuthenticated = true
            await self.refreshAccountAndDevices()
        }
    }

    public func signInWithOAuth(provider: OAuthProvider = .web) async {
        await performAuthAction {
            let (authorizeURL, pkce) = try await self.authManager.prepareOAuthAuthorization(provider: provider)
            let callbackURL = try await self.oauthRunner.authenticate(url: authorizeURL)
            _ = try await self.authManager.completeOAuthCallback(url: callbackURL, expectedPKCE: pkce)
            self.isAuthenticated = true
            await self.refreshAccountAndDevices()
        }
    }

    public func handleDeepLink(_ url: URL) async {
        guard url.scheme?.lowercased() == AurelixContractConstants.callbackScheme else { return }
        await performAuthAction {
            _ = try await self.authManager.completeOAuthCallback(url: url)
            self.isAuthenticated = true
            await self.refreshAccountAndDevices()
        }
    }

    public func signOut() async {
        isBusy = true
        defer { isBusy = false }
        await authManager.logout()
        isAuthenticated = false
        accountSummary = nil
        devices = []
        lastErrorMessage = nil
    }

    public func refreshAccountAndDevices() async {
        guard isAuthenticated else { return }
        lastErrorMessage = nil
        do {
            let token = try await authManager.validAccessToken()
            async let summaryTask = api.fetchAccountSummary(accessToken: token)
            async let devicesTask = api.fetchDevices(accessToken: token)

            let (summary, deviceList) = try await (summaryTask, devicesTask)
            accountSummary = summary
            devices = deviceList
        } catch {
            handleServiceError(error)
        }
    }

    public func revokeDevice(_ device: ClientDevice) async {
        guard isAuthenticated else { return }
        lastErrorMessage = nil
        do {
            let token = try await authManager.validAccessToken()
            try await api.revokeDevice(deviceId: device.id, accessToken: token)
            devices.removeAll { $0.id == device.id }
            if device.isCurrent {
                await signOut()
            }
        } catch {
            handleServiceError(error)
        }
    }

    public func syncPrimaryMembershipSubscription(forceRefresh: Bool = false) async {
        guard isAuthenticated else {
            lastErrorMessage = "Sign in first to sync your Aurelix subscription."
            return
        }
        guard let membership = accountSummary?.primaryMembership else {
            lastErrorMessage = "No active membership found on this account."
            return
        }
        await syncMembershipSubscription(membership, forceRefresh: forceRefresh)
    }

    public func syncMembershipSubscription(_ membership: SubscriptionPlan, forceRefresh: Bool = false) async {
        guard isAuthenticated else {
            lastErrorMessage = "Sign in first to sync your Aurelix subscription."
            return
        }

        isBusy = true
        lastErrorMessage = nil
        defer { isBusy = false }

        do {
            let token = try await authManager.validAccessToken()
            let outcome = try await profileManager.syncMembershipSubscription(
                membershipId: membership.membershipId,
                planName: membership.planName,
                accessToken: token,
                api: api,
                forceRefresh: forceRefresh
            )
            await refreshProfileList()
            await onProfileActivated?(outcome.profile, outcome.didChangeContent)
        } catch {
            handleServiceError(error)
        }
    }

    public func importSubscriptionURL(_ urlString: String, forceRefresh: Bool = false) async {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            lastErrorMessage = AurelixServiceError.invalidURL(trimmed).localizedDescription
            return
        }

        isBusy = true
        lastErrorMessage = nil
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
            handleServiceError(error)
        }
    }

    public func importLocalYAML(_ yaml: String, name: String) async {
        isBusy = true
        lastErrorMessage = nil
        defer { isBusy = false }

        do {
            let profile = try await profileManager.importLocalYAML(yaml, name: name)
            await refreshProfileList()
            await onProfileActivated?(profile, true)
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    public func activateProfile(_ profile: StoredProfile) async {
        lastErrorMessage = nil
        do {
            let activated = try await profileManager.setActiveProfile(id: profile.id)
            await refreshProfileList()
            await onProfileActivated?(activated, true)
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    public func deleteProfile(_ profile: StoredProfile) async {
        lastErrorMessage = nil
        do {
            try await profileManager.deleteProfile(id: profile.id)
            await refreshProfileList()
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    public func refreshProfileList() async {
        profiles = await profileManager.listProfiles()
        activeProfile = await profileManager.activeProfile()
    }

    // MARK: - Internals

    private func performAuthAction(_ action: () async throws -> Void) async {
        isBusy = true
        lastErrorMessage = nil
        upgradeRequiredMessage = nil
        defer { isBusy = false }

        do {
            try await action()
        } catch {
            handleServiceError(error)
        }
    }

    private func handleServiceError(_ error: Error) {
        if let serviceError = error as? AurelixServiceError {
            switch serviceError {
            case .clientUpgradeRequired(let message):
                upgradeRequiredMessage = message
            case .tokenReuseDetected, .unauthorized:
                isAuthenticated = false
                accountSummary = nil
                devices = []
            case .cancelled:
                return
            default:
                break
            }
        }
        lastErrorMessage = error.localizedDescription
    }

    private static func keychainKey(for url: URL) -> String {
        let host = url.host?.lowercased() ?? "default"
        let port = url.port.map { ":\($0)" } ?? ""
        return "auth.tokens.\(host)\(port)"
    }
}
