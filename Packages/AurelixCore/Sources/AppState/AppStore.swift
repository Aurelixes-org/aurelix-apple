import AurelixService
import AurelixShared
import Foundation
import MihomoCore
import PrivilegedHelperClient
import ServiceManagement
import SystemProxyCore

@MainActor
public final class AppStore: ObservableObject {
    @Published public private(set) var lifecycleState: CoreLifecycleState = .stopped
    @Published public private(set) var proxyMode: ProxyMode = .rule
    @Published public private(set) var systemProxyEnabled = false
    @Published public private(set) var tunModeEnabled = false
    @Published public private(set) var helperInstallState: HelperDaemonInstallState = .notRegistered
    @Published public private(set) var mixedPort: Int = AppDefaults.Network.defaultMixedPort
    @Published public private(set) var allowLan = false
    @Published public private(set) var logLevel: String = AppDefaults.Network.defaultLogLevel
    @Published public private(set) var launchAtLoginEnabled = false
    @Published public private(set) var activeProfileName: String = "Bootstrap (No profile imported)"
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
    @Published public private(set) var recoveredStaleProxyOnLaunch = false {
        didSet {
            recoveredNoticeDismissTask?.cancel()
            guard recoveredStaleProxyOnLaunch else { return }
            recoveredNoticeDismissTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(5))
                guard !Task.isCancelled else { return }
                self?.recoveredStaleProxyOnLaunch = false
            }
        }
    }

    public func dismissError() {
        lastErrorNotice = nil
    }

    public func dismissRecoveredProxyNotice() {
        recoveredStaleProxyOnLaunch = false
    }

    private static let preferredSystemProxyKey = "aurelix.pref.systemProxyEnabled"
    private static let preferredTunModeKey = "aurelix.pref.tunModeEnabled"

    public private(set) var preferredSystemProxyEnabled: Bool {
        get {
            if UserDefaults.standard.object(forKey: Self.preferredSystemProxyKey) == nil {
                return true
            }
            return UserDefaults.standard.bool(forKey: Self.preferredSystemProxyKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.preferredSystemProxyKey)
        }
    }

    public private(set) var preferredTunModeEnabled: Bool {
        get {
            if UserDefaults.standard.object(forKey: Self.preferredTunModeKey) == nil {
                return true
            }
            return UserDefaults.standard.bool(forKey: Self.preferredTunModeKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.preferredTunModeKey)
        }
    }

    public var tunHelperInstalled: Bool {
        helperInstallState == .enabled
    }

    public var helperUpdateRequired: Bool {
        helperInstallState == .needsUpdate
    }

    public let trafficStore = TrafficStore()
    public let connectionStore = ConnectionStore()
    public let logStore = LogStore()
    public let proxyStore = ProxyStore()
    public let ruleStore: RuleStore
    public let accountStore: AccountStore

    public let paths: AppPaths
    private let processManager: MihomoProcessManager
    private let userMihomoClient: MihomoClient
    private let privilegedMihomoClient: MihomoClient
    private let helperClient: PrivilegedHelperClient
    private let helperServiceManager: HelperServiceManager
    private let systemProxyManager: SystemProxyManager
    private var activeSourceProfileURL: URL?
    private var hasBootstrapped = false
    private var errorDismissTask: Task<Void, Never>?
    private var recoveredNoticeDismissTask: Task<Void, Never>?
    private var connectionGuardTask: Task<Void, Never>?
    private var backgroundBindTask: Task<Void, Never>?

    /// Active-connection heartbeat interval to detect remote device unbind / plan expiration.
    private static let connectionGuardIntervalSeconds: UInt64 = AppDefaults.Timing.connectionGuardIntervalSeconds
    /// Minimum interval between foreground-activation refreshes.
    private static let foregroundSyncMinIntervalSeconds: TimeInterval = AppDefaults.Timing.foregroundSyncMinIntervalSeconds

    private var isRunningPrivilegedKernel: Bool {
        if case .running(let mode, _) = lifecycleState {
            return mode == .privileged
        }
        return false
    }

    private var activeMihomoClient: MihomoClient {
        (isRunningPrivilegedKernel || tunModeEnabled) ? privilegedMihomoClient : userMihomoClient
    }

    public init(paths: AppPaths = .default) {
        self.paths = paths
        self.processManager = MihomoProcessManager(paths: paths)
        self.userMihomoClient = MihomoClient(socketPath: paths.userSocketPath)
        self.privilegedMihomoClient = MihomoClient(socketPath: paths.privilegedSocketPath)
        self.helperClient = PrivilegedHelperClient(socketPath: paths.helperSocketPath)
        self.helperServiceManager = HelperServiceManager()
        self.systemProxyManager = SystemProxyManager(paths: paths)
        self.ruleStore = RuleStore(paths: paths)
        self.accountStore = AccountStore(paths: paths)
    }

    public func bootstrapOnLaunch() async {
        guard !hasBootstrapped else { return }
        hasBootstrapped = true

        let recovered = await systemProxyManager.recoverStaleSnapshotIfNeeded()
        recoveredStaleProxyOnLaunch = recovered
        if recovered {
            logStore.append(level: "warning", message: "Recovered stale system proxy snapshot from a previous abnormal exit.")
        }

        await processManager.setHandlers(
            onOutput: { [weak self] line in
                Task { @MainActor in
                    self?.logStore.append(level: "kernel", message: line)
                }
            },
            onUnexpectedExit: { [weak self] exitCode in
                Task { @MainActor in
                    await self?.handleUnexpectedKernelExit(exitCode: exitCode)
                }
            }
        )

        accountStore.onProfileActivated = { [weak self] profile, contentChanged in
            await self?.applyActivatedProfile(profile, contentChanged: contentChanged)
        }
        accountStore.onSessionInvalidated = { [weak self] in
            await self?.handleSessionInvalidated()
        }

        await accountStore.bootstrap()
        refreshLaunchAtLoginStatus()
        refreshHelperStatus()
        Task { [weak self] in
            await self?.verifyHelperStatus()
        }

        if let active = accountStore.activeProfile {
            activeSourceProfileURL = await accountStore.profileManager.fileURL(for: active)
            activeProfileName = active.name
            loadOfflineProxiesFromActiveProfile()
        }
    }

    public func startKernel() async {
        guard !lifecycleState.isRunning,
              lifecycleState != .starting,
              lifecycleState != .stopping else { return }
        let helperState = await verifyHelperStatus()
        if helperState == .enabled {
            await startPrivilegedKernel(tunEnabled: tunModeEnabled)
            return
        }
        await startUserKernel()
    }

    private func startUserKernel() async {
        lastErrorNotice = nil
        lifecycleState = .starting

        do {
            try paths.ensureDirectoriesExist()
            try prepareRuntimeConfig(
                tunEnabled: false,
                includeTunConfig: false,
                socketPath: paths.userSocketPath
            )

            let version = try await processManager.start(runtimeConfigPath: paths.runtimeConfigFile)
            lifecycleState = .running(mode: .user, version: version.version)
            logStore.append(level: "info", message: "Mihomo \(version.version) started on UDS \(paths.userSocketPath)")

            trafficStore.startStreaming(using: userMihomoClient)
            logStore.startStreaming(using: userMihomoClient, level: logLevel)
            await proxyStore.syncAfterKernelStart(using: userMihomoClient)
        } catch {
            lifecycleState = .failed(error.localizedDescription)
            lastErrorNotice = AppNoticeMapper.map(error)
            logStore.append(level: "error", message: error.localizedDescription)
        }
    }

    @discardableResult
    private func startPrivilegedKernel(tunEnabled enableTun: Bool) async -> Bool {
        guard lifecycleState != .starting, lifecycleState != .stopping else {
            return false
        }
        lastErrorNotice = nil
        let currentHelperState = await verifyHelperStatus()
        if currentHelperState == .needsUpdate {
            lastErrorNotice = .helperUpdateRequired
            return false
        }
        guard currentHelperState == .enabled else {
            lastErrorNotice = .tunHelperRequired
            return false
        }
        guard let binaryURL = AppPaths.resolveMihomoBinaryURL() else {
            lastErrorNotice = .kernelUnavailable
            return false
        }

        lifecycleState = .starting
        trafficStore.stopStreaming()
        connectionStore.stopStreaming()
        logStore.stopStreaming()
        await processManager.stop()

        do {
            try paths.ensureDirectoriesExist()
            do {
                let seedReport = try GeoDataSeeder.seedIfNeeded(
                    into: paths.applicationSupportDirectory,
                    derivedFromMihomoBinaryPath: binaryURL.path
                )
                if !seedReport.seededFiles.isEmpty {
                    logStore.append(
                        level: "info",
                        message: "Seeded bundled geodata for privileged kernel: \(seedReport.seededFiles.joined(separator: ", "))."
                    )
                }
            } catch {
                logStore.append(
                    level: "warning",
                    message: "Failed to seed bundled geodata before privileged start: \(error.localizedDescription)"
                )
            }

            try prepareRuntimeConfig(
                tunEnabled: enableTun,
                includeTunConfig: true,
                socketPath: paths.privilegedSocketPath
            )

            _ = try await helperClient.startMihomo(
                binaryPath: binaryURL.path,
                configPath: paths.runtimeConfigFile.path,
                workingDirectory: paths.applicationSupportDirectory.path,
                mihomoSocketPath: paths.privilegedSocketPath
            )

            let version = try await waitForKernelReady(client: privilegedMihomoClient, timeout: AppDefaults.Timing.kernelReadinessTimeoutSeconds)
            tunModeEnabled = enableTun
            lifecycleState = .running(mode: .privileged, version: version.version)
            logStore.append(
                level: "info",
                message: "Mihomo \(version.version) started via Privileged Helper (TUN: \(enableTun ? "on" : "off"))."
            )

            trafficStore.startStreaming(using: privilegedMihomoClient)
            logStore.startStreaming(using: privilegedMihomoClient, level: logLevel)

            // Run TUN DNS takeover and initial proxy synchronization concurrently
            // to avoid serializing networksetup writes behind UDS proxy queries.
            let proxySyncTask = Task { @MainActor in
                await self.proxyStore.syncAfterKernelStart(using: self.privilegedMihomoClient)
            }
            if enableTun {
                // Point active macOS network services to 198.18.0.2 so LAN/IPv6 router DNS
                // never bypasses Mihomo's TUN dns-hijack (e.g. terminal curl resolving poisoned IPs).
                do {
                    try await systemProxyManager.enableTunDNS()
                } catch {
                    logStore.append(level: "warning", message: "TUN DNS takeover failed: \(error.localizedDescription)")
                }
            }
            await proxySyncTask.value
            return true
        } catch let helperError as PrivilegedHelperError where {
            switch helperError {
            case .protocolIncompatible, .decodingFailed: return true
            default: return false
            }
        }() {
            tunModeEnabled = false
            helperInstallState = .needsUpdate
            lifecycleState = .stopped
            lastErrorNotice = .helperUpdateRequired
            logStore.append(level: "warning", message: helperError.localizedDescription)
            return false
        } catch {
            tunModeEnabled = false
            lifecycleState = .failed(error.localizedDescription)
            lastErrorNotice = AppNoticeMapper.map(error)
            logStore.append(level: "error", message: error.localizedDescription)
            return false
        }
    }

    public func stopKernel() async {
        stopConnectionGuard()
        backgroundBindTask?.cancel()
        backgroundBindTask = nil
        let wasPrivileged = isRunningPrivilegedKernel || tunModeEnabled
        lifecycleState = .stopping
        if systemProxyEnabled {
            await setSystemProxyEnabled(false)
        }
        trafficStore.stopStreaming()
        connectionStore.stopStreaming()
        connectionStore.clear()
        logStore.stopStreaming()
        if tunModeEnabled {
            try? await systemProxyManager.disableTunDNS()
            tunModeEnabled = false
        }
        if wasPrivileged || tunHelperInstalled {
            _ = try? await helperClient.stopMihomo()
        }
        await processManager.stop()
        lifecycleState = .stopped
        loadOfflineProxiesFromActiveProfile()
        logStore.append(level: "info", message: "Mihomo stopped.")
    }

    public func setSystemProxyEnabled(
        _ enable: Bool,
        persistPreference: Bool = true,
        skipEligibilityCheck: Bool = false
    ) async {
        lastErrorNotice = nil
        do {
            if enable {
                if !skipEligibilityCheck && !tunModeEnabled {
                    guard await validateAndBindForConnection() else { return }
                }
                if !lifecycleState.isRunning {
                    await startKernel()
                    guard lifecycleState.isRunning else { return }
                }
                try await systemProxyManager.enable(host: AppDefaults.Network.loopbackHost, port: mixedPort)
                systemProxyEnabled = true
                if persistPreference {
                    preferredSystemProxyEnabled = true
                }
                syncConnectionGuardLifecycle()
                logStore.append(level: "info", message: "System proxy enabled (127.0.0.1:\(mixedPort)).")
            } else {
                try await systemProxyManager.disable()
                systemProxyEnabled = false
                if persistPreference {
                    preferredSystemProxyEnabled = false
                }
                syncConnectionGuardLifecycle()
                logStore.append(level: "info", message: "System proxy disabled and restored from snapshot.")
            }
        } catch {
            lastErrorNotice = AppNoticeMapper.map(error)
            logStore.append(level: "error", message: error.localizedDescription)
        }
    }

    public func setProxyMode(_ mode: ProxyMode) async {
        lastErrorNotice = nil
        proxyMode = mode
        guard lifecycleState.isRunning else { return }
        do {
            try await activeMihomoClient.patchConfigs(MihomoConfigPatch(mode: mode))
            if mode == .global {
                await proxyStore.ensureGlobalGroupUsesProxy(using: activeMihomoClient)
            }
            logStore.append(level: "info", message: "Switched routing mode to \(mode.displayName).")
        } catch {
            lastErrorNotice = AppNoticeMapper.map(error)
            logStore.append(level: "error", message: error.localizedDescription)
        }
    }

    public func importYAMLContent(_ yaml: String, name: String) async {
        lastErrorNotice = nil
        await accountStore.importLocalYAML(yaml, name: name)
        if let err = accountStore.lastErrorNotice {
            lastErrorNotice = err
            logStore.append(level: "error", message: "Import YAML failed: \(err)")
        }
    }

    public func importSubscriptionURL(_ urlString: String) async {
        lastErrorNotice = nil
        await accountStore.importSubscriptionURL(urlString)
        if let err = accountStore.lastErrorNotice {
            lastErrorNotice = err
            logStore.append(level: "error", message: "Import subscription failed: \(err)")
        }
    }

    private func applyActivatedProfile(_ profile: StoredProfile, contentChanged: Bool) async {
        lastErrorNotice = nil
        let fileURL = await accountStore.profileManager.fileURL(for: profile)
        activeSourceProfileURL = fileURL
        activeProfileName = profile.name
        loadOfflineProxiesFromActiveProfile()

        guard contentChanged else {
            logStore.append(level: "info", message: "Profile '\(profile.name)' is already up to date (304 Not Modified).")
            return
        }

        do {
            let execMode: KernelExecutionMode = isRunningPrivilegedKernel ? .privileged : .user
            try prepareRuntimeConfig(
                tunEnabled: tunModeEnabled,
                includeTunConfig: execMode == .privileged,
                socketPath: execMode == .privileged ? paths.privilegedSocketPath : paths.userSocketPath
            )
            if lifecycleState.isRunning {
                let client = execMode == .privileged ? privilegedMihomoClient : userMihomoClient
                lifecycleState = .reloading
                do {
                    try await client.reloadConfig(path: paths.runtimeConfigFile.path, force: true)
                    // Mihomo unlinks and re-binds external-controller-unix during PUT /configs?force=true,
                    // so poll briefly until the control socket is accepting connections again.
                    let version = try await waitForKernelReady(client: client, timeout: AppDefaults.Timing.kernelReconnectTimeoutSeconds)
                    lifecycleState = .running(mode: execMode, version: version.version)
                    trafficStore.startStreaming(using: client)
                    logStore.startStreaming(using: client, level: logLevel)
                    await proxyStore.syncAfterKernelStart(using: client)
                    logStore.append(level: "info", message: "Hot-reloaded profile '\(profile.name)'.")
                } catch {
                    // Never leave lifecycleState stuck in .reloading.
                    if let version = try? await waitForKernelReady(client: client, timeout: AppDefaults.Timing.kernelQuickProbeTimeoutSeconds) {
                        lifecycleState = .running(mode: execMode, version: version.version)
                    } else {
                        lifecycleState = .stopped
                    }
                    throw error
                }
            } else {
                logStore.append(level: "info", message: "Synced profile '\(profile.name)' (ready for connection).")
            }
        } catch {
            lastErrorNotice = AppNoticeMapper.map(error)
            logStore.append(level: "error", message: error.localizedDescription)
        }
    }

    public func refreshProxies() async {
        if lifecycleState.isRunning {
            do {
                try await proxyStore.refresh(using: activeMihomoClient)
            } catch {
                lastErrorNotice = AppNoticeMapper.map(error)
            }
        } else {
            await accountStore.syncPrimaryMembershipSubscription(forceRefresh: false)
            loadOfflineProxiesFromActiveProfile()
        }
    }

    public func selectProxy(_ proxyName: String, in groupName: String) async {
        if lifecycleState.isRunning {
            do {
                try await proxyStore.select(proxy: proxyName, in: groupName, using: activeMihomoClient)
                logStore.append(level: "info", message: "Selected '\(proxyName)' in group '\(groupName)'.")
            } catch {
                lastErrorNotice = AppNoticeMapper.map(error)
            }
        } else {
            proxyStore.selectOffline(proxy: proxyName, in: groupName)
        }
    }

    public func testGroupDelay(_ groupName: String) async {
        ensureEndpointsLoadedFromActiveProfile()
        await proxyStore.testGroupDelayDirect(group: groupName)
    }

    public func testProxyDelay(_ proxyName: String) async {
        ensureEndpointsLoadedFromActiveProfile()
        await proxyStore.testProxyDelayDirect(name: proxyName)
    }

    private func ensureEndpointsLoadedFromActiveProfile() {
        guard proxyStore.endpointsByName.isEmpty,
              let url = activeSourceProfileURL,
              let yaml = try? String(contentsOf: url, encoding: .utf8) else {
            return
        }
        proxyStore.loadEndpointsFromYAML(yaml)
    }

    public func startConnectionsStreaming() {
        guard lifecycleState.isRunning else { return }
        connectionStore.startStreaming(using: activeMihomoClient)
    }

    public func stopConnectionsStreaming() {
        connectionStore.stopStreaming()
    }

    public func closeConnection(id: String) async {
        guard lifecycleState.isRunning else { return }
        do {
            try await connectionStore.closeConnection(id: id, using: activeMihomoClient)
        } catch {
            lastErrorNotice = AppNoticeMapper.map(error)
        }
    }

    public func closeAllConnections() async {
        guard lifecycleState.isRunning else { return }
        do {
            try await connectionStore.closeAll(using: activeMihomoClient)
            logStore.append(level: "info", message: "Closed all active connections.")
        } catch {
            lastErrorNotice = AppNoticeMapper.map(error)
        }
    }

    // MARK: - Custom Quick Rules

    @discardableResult
    public func addQuickRule(
        rawInput: String,
        preferredMatchType: CustomRuleMatchType? = nil,
        action: CustomRuleAction,
        closeMatchingConnections: Bool = true
    ) async -> CustomRule? {
        lastErrorNotice = nil
        switch CustomRuleInputParser.parse(rawInput: rawInput, preferredMatchType: preferredMatchType) {
        case .failure:
            lastErrorNotice = .invalidCustomRuleInput
            return nil
        case .success(let parsed):
            let rule = ruleStore.upsert(
                matchType: parsed.matchType,
                value: parsed.value,
                action: action
            )
            let matchingConnectionIDs = closeMatchingConnections
                ? connectionStore.connections.filter { rule.matchesConnection($0) }.map(\.id)
                : []
            await reloadRuntimeConfigAfterRuleChange(
                logMessage: "Applied custom rule: \(rule.matchType.rawValue),\(rule.value),\(rule.action.rawValue)."
            )
            if closeMatchingConnections, !matchingConnectionIDs.isEmpty, lifecycleState.isRunning {
                await closeConnections(ids: matchingConnectionIDs)
            }
            return rule
        }
    }

    public func toggleCustomRule(id: UUID) async {
        lastErrorNotice = nil
        guard let existing = ruleStore.rules.first(where: { $0.id == id }) else { return }
        let matchingConnectionIDs = connectionStore.connections
            .filter { existing.matchesConnection($0) }
            .map(\.id)
        ruleStore.toggleEnabled(id: id)
        await reloadRuntimeConfigAfterRuleChange(
            logMessage: "Toggled custom rule \(existing.matchType.rawValue),\(existing.value)."
        )
        if !matchingConnectionIDs.isEmpty, lifecycleState.isRunning {
            await closeConnections(ids: matchingConnectionIDs)
        }
    }

    public func updateCustomRuleAction(id: UUID, action: CustomRuleAction) async {
        lastErrorNotice = nil
        guard let existing = ruleStore.rules.first(where: { $0.id == id }),
              existing.action != action else {
            return
        }
        let matchingConnectionIDs = connectionStore.connections
            .filter { existing.matchesConnection($0) }
            .map(\.id)
        ruleStore.updateAction(id: id, action: action)
        await reloadRuntimeConfigAfterRuleChange(
            logMessage: "Updated custom rule \(existing.matchType.rawValue),\(existing.value) to \(action.rawValue)."
        )
        if !matchingConnectionIDs.isEmpty, lifecycleState.isRunning {
            await closeConnections(ids: matchingConnectionIDs)
        }
    }

    public func deleteCustomRule(id: UUID) async {
        lastErrorNotice = nil
        guard let existing = ruleStore.rules.first(where: { $0.id == id }) else { return }
        let matchingConnectionIDs = connectionStore.connections
            .filter { existing.matchesConnection($0) }
            .map(\.id)
        ruleStore.delete(id: id)
        await reloadRuntimeConfigAfterRuleChange(
            logMessage: "Deleted custom rule \(existing.matchType.rawValue),\(existing.value)."
        )
        if !matchingConnectionIDs.isEmpty, lifecycleState.isRunning {
            await closeConnections(ids: matchingConnectionIDs)
        }
    }

    public func clearCustomRules() async {
        lastErrorNotice = nil
        guard !ruleStore.rules.isEmpty else { return }
        ruleStore.clearAll()
        await reloadRuntimeConfigAfterRuleChange(
            logMessage: "Cleared all custom rules."
        )
    }

    private func closeConnections(ids: [String]) async {
        guard lifecycleState.isRunning else { return }
        let client = activeMihomoClient
        for id in ids {
            try? await connectionStore.closeConnection(id: id, using: client)
        }
    }

    private func reloadRuntimeConfigAfterRuleChange(logMessage: String) async {
        do {
            let execMode: KernelExecutionMode = isRunningPrivilegedKernel ? .privileged : .user
            try prepareRuntimeConfig(
                tunEnabled: tunModeEnabled,
                includeTunConfig: execMode == .privileged,
                socketPath: execMode == .privileged ? paths.privilegedSocketPath : paths.userSocketPath
            )
            guard lifecycleState.isRunning else {
                logStore.append(level: "info", message: logMessage)
                return
            }

            let client = execMode == .privileged ? privilegedMihomoClient : userMihomoClient
            let wasStreamingConnections = connectionStore.isStreaming
            lifecycleState = .reloading
            do {
                try await client.reloadConfig(path: paths.runtimeConfigFile.path, force: true)
                let version = try await waitForKernelReady(client: client, timeout: AppDefaults.Timing.kernelReconnectTimeoutSeconds)
                lifecycleState = .running(mode: execMode, version: version.version)
                trafficStore.startStreaming(using: client)
                logStore.startStreaming(using: client, level: logLevel)
                if wasStreamingConnections {
                    connectionStore.startStreaming(using: client)
                }
                await proxyStore.syncAfterKernelStart(using: client)
                logStore.append(level: "info", message: logMessage)
            } catch {
                if let version = try? await waitForKernelReady(client: client, timeout: AppDefaults.Timing.kernelQuickProbeTimeoutSeconds) {
                    lifecycleState = .running(mode: execMode, version: version.version)
                    if wasStreamingConnections {
                        connectionStore.startStreaming(using: client)
                    }
                } else {
                    lifecycleState = .stopped
                }
                throw error
            }
        } catch {
            lastErrorNotice = AppNoticeMapper.map(error)
            logStore.append(level: "error", message: error.localizedDescription)
        }
    }

    // MARK: - Privileged TUN Mode & Helper Management

    public func refreshHelperStatus() {
        helperInstallState = helperServiceManager.status()
    }

    @discardableResult
    public func verifyHelperStatus() async -> HelperDaemonInstallState {
        let state = await helperServiceManager.probeStatus(using: helperClient)
        helperInstallState = state
        return state
    }

    @discardableResult
    public func installHelper() async -> Bool {
        lastErrorNotice = nil
        if isRunningPrivilegedKernel || tunModeEnabled {
            await stopKernel()
        }
        do {
            helperInstallState = try await helperServiceManager.install()
            logStore.append(level: "info", message: "Installed network service (\(helperInstallState.displayName)).")
            return helperInstallState == .enabled
        } catch HelperServiceInstallError.userCancelled {
            refreshHelperStatus()
            return false
        } catch {
            lastErrorNotice = AppNoticeMapper.map(error)
            logStore.append(level: "error", message: "Helper install failed: \(error.localizedDescription)")
            refreshHelperStatus()
            return false
        }
    }

    public func uninstallHelper() async {
        lastErrorNotice = nil
        if tunModeEnabled {
            await setTunModeEnabled(false)
        }
        do {
            helperInstallState = try await helperServiceManager.uninstall()
            logStore.append(level: "info", message: "Uninstalled network service.")
        } catch HelperServiceInstallError.userCancelled {
            refreshHelperStatus()
        } catch {
            lastErrorNotice = AppNoticeMapper.map(error)
            logStore.append(level: "error", message: "Helper uninstall failed: \(error.localizedDescription)")
            refreshHelperStatus()
        }
    }

    public func openHelperSystemSettings() {
        helperServiceManager.openSystemSettingsLoginItems()
    }

    @discardableResult
    public func setTunModeEnabled(
        _ enable: Bool,
        persistPreference: Bool = true,
        skipEligibilityCheck: Bool = false
    ) async -> Bool {
        lastErrorNotice = nil
        if enable {
            if !skipEligibilityCheck && !systemProxyEnabled {
                guard await validateAndBindForConnection() else { return false }
            }
            let currentHelperState = await verifyHelperStatus()
            if currentHelperState == .needsUpdate {
                lastErrorNotice = .helperUpdateRequired
                return false
            }
            guard currentHelperState == .enabled else {
                lastErrorNotice = .tunHelperRequired
                return false
            }

            // Fast hot-toggle path: privileged Mihomo is already running -> PATCH tun.enable=true
            // without restarting the kernel or interrupting 127.0.0.1:mixedPort.
            if isRunningPrivilegedKernel {
                if tunModeEnabled {
                    if persistPreference {
                        preferredTunModeEnabled = true
                    }
                    return true
                }
                do {
                    try prepareRuntimeConfig(
                        tunEnabled: true,
                        includeTunConfig: true,
                        socketPath: paths.privilegedSocketPath
                    )
                    try await hotToggleTunOnPrivilegedKernel(enable: true)
                    do {
                        try await systemProxyManager.enableTunDNS()
                    } catch {
                        logStore.append(level: "warning", message: "TUN DNS takeover failed: \(error.localizedDescription)")
                    }
                    tunModeEnabled = true
                    if persistPreference {
                        preferredTunModeEnabled = true
                    }
                    syncConnectionGuardLifecycle()
                    logStore.append(level: "info", message: "Hot-enabled TUN mode on privileged Mihomo kernel.")
                    return true
                } catch {
                    logStore.append(
                        level: "warning",
                        message: "Hot-enabling TUN failed (\(error.localizedDescription)); restarting privileged kernel."
                    )
                }
            }

            let started = await startPrivilegedKernel(tunEnabled: true)
            if started {
                if persistPreference {
                    preferredTunModeEnabled = true
                }
                syncConnectionGuardLifecycle()
            }
            return started
        } else {
            if persistPreference {
                preferredTunModeEnabled = false
            }
            guard tunModeEnabled else { return true }

            // Always restore system DNS and flush Fake-IP cache when leaving TUN mode.
            try? await systemProxyManager.disableTunDNS()

            // Fast hot-toggle path: System Proxy remains enabled -> keep the single privileged
            // Mihomo kernel alive and listening on 127.0.0.1:mixedPort, only disabling TUN.
            if isRunningPrivilegedKernel && systemProxyEnabled {
                do {
                    try prepareRuntimeConfig(
                        tunEnabled: false,
                        includeTunConfig: true,
                        socketPath: paths.privilegedSocketPath
                    )
                    try await hotToggleTunOnPrivilegedKernel(enable: false)
                    tunModeEnabled = false
                    syncConnectionGuardLifecycle()
                    logStore.append(
                        level: "info",
                        message: "Hot-disabled TUN mode; keeping privileged Mihomo running for System Proxy (127.0.0.1:\(mixedPort))."
                    )
                    return true
                } catch {
                    logStore.append(
                        level: "warning",
                        message: "Hot-disabling TUN failed (\(error.localizedDescription)); falling back to kernel restart."
                    )
                }
            }

            // Full stop path (neither TUN nor System Proxy will remain, or hot-toggle failed).
            lifecycleState = .stopping
            trafficStore.stopStreaming()
            connectionStore.stopStreaming()
            logStore.stopStreaming()
            proxyStore.clear()
            _ = try? await helperClient.stopMihomo()
            tunModeEnabled = false
            syncConnectionGuardLifecycle()
            lifecycleState = .stopped
            loadOfflineProxiesFromActiveProfile()
            logStore.append(level: "info", message: "Disabled Privileged TUN mode.")

            if systemProxyEnabled {
                await startKernel()
                if !lifecycleState.isRunning {
                    // Never leave the user offline with System Proxy pointing to a dead port.
                    logStore.append(
                        level: "error",
                        message: "Failed to restart Mihomo for System Proxy after disabling TUN; auto-disabling System Proxy to preserve connectivity."
                    )
                    await setSystemProxyEnabled(false, persistPreference: false)
                }
            }
            return true
        }
    }

    private func hotToggleTunOnPrivilegedKernel(enable: Bool) async throws {
        do {
            try await privilegedMihomoClient.patchConfigs(
                MihomoConfigPatch(tun: .init(enable: enable))
            )
        } catch {
            // Fallback to in-place config reload inside the same privileged Mihomo process.
            try await privilegedMihomoClient.reloadConfig(path: paths.runtimeConfigFile.path, force: true)
            let version = try await waitForKernelReady(client: privilegedMihomoClient, timeout: AppDefaults.Timing.kernelReconnectTimeoutSeconds)
            lifecycleState = .running(mode: .privileged, version: version.version)
            trafficStore.startStreaming(using: privilegedMihomoClient)
            logStore.startStreaming(using: privilegedMihomoClient, level: logLevel)
            await proxyStore.syncAfterKernelStart(using: privilegedMihomoClient)
        }
    }

    public func toggleQuickConnect() async {
        guard lifecycleState != .starting, lifecycleState != .stopping else { return }

        if systemProxyEnabled || tunModeEnabled {
            // Disconnect without overwriting the user's remembered System Proxy / TUN preferences.
            if systemProxyEnabled {
                await setSystemProxyEnabled(false, persistPreference: false)
            }
            if tunModeEnabled {
                await setTunModeEnabled(false, persistPreference: false)
            }
            if lifecycleState.isRunning {
                await stopKernel()
            }
        } else {
            guard await validateAndBindForConnection() else { return }

            // Restore the user's remembered System Proxy / TUN choices.
            let helperState = await verifyHelperStatus()
            let shouldEnableTun = preferredTunModeEnabled && (helperState == .enabled)
            let shouldEnableSystemProxy = preferredSystemProxyEnabled || !shouldEnableTun

            if shouldEnableTun {
                let tunStarted = await setTunModeEnabled(true, persistPreference: false, skipEligibilityCheck: true)
                // Stop immediately on failure so we preserve the error notice and never launch a
                // second conflicting kernel startup inside `setSystemProxyEnabled`.
                guard tunStarted else { return }
            }
            if shouldEnableSystemProxy {
                await setSystemProxyEnabled(true, persistPreference: false, skipEligibilityCheck: true)
            }
        }
    }

    /// Unbinds this Mac from its plan, immediately disconnecting System Proxy / TUN
    /// and stopping the kernel while keeping the user signed in.
    /// Other devices cannot be unbound from the client.
    public func unbindDevice(_ device: ClientDevice) async {
        guard device.isCurrent else { return }
        let isActiveMembershipDevice = device.membershipId == nil
            || device.membershipId == accountStore.activeMembershipPlan?.membershipId
        if isActiveMembershipDevice && (systemProxyEnabled || tunModeEnabled || lifecycleState.isRunning) {
            await stopKernel()
        }
        await accountStore.revokeDevice(device)
    }

    /// Validates active plan eligibility (account status, active unexpired plan, traffic quota,
    /// and per-plan device slot binding via `POST /v1/client/devices`) before allowing a connection.
    public func validateAndBindForConnection() async -> Bool {
        guard accountStore.isAuthenticated else { return true }

        if accountStore.accountSummary == nil {
            await accountStore.refreshAccountAndDevices()
        }

        guard let summary = accountStore.accountSummary else {
            return true
        }

        guard summary.user.status.lowercased() == "active" else {
            lastErrorNotice = .accountDisabled
            return false
        }

        guard let plan = accountStore.activeMembershipPlan,
              plan.isActive,
              plan.expiresAt > Date() else {
            if let exhaustedPlan = summary.memberships.first(where: { $0.isQuotaExhausted && $0.expiresAt > Date() }) {
                lastErrorNotice = .planQuotaExhausted(planName: exhaustedPlan.planName)
            } else {
                lastErrorNotice = .noActivePlan
            }
            return false
        }

        // Check current plan traffic quota + traffic pack balance
        if let total = plan.monthlyTrafficBytes, total > 0 {
            let used = plan.usage?.billedTotalBytes ?? plan.usedTrafficBytes ?? 0
            if used >= total,
               let traffic = accountStore.trafficAccount,
               traffic.balanceBytes <= 0 {
                lastErrorNotice = .planQuotaExhausted(planName: plan.planName)
                return false
            }
        }

        // If this Mac is already known to be bound to this plan from the latest account sync,
        // connect immediately without blocking on a cold network RTT and re-verify in the background.
        let alreadyBoundLocally = accountStore
            .devices(for: plan.membershipId)
            .contains(where: \.isCurrent)
        if alreadyBoundLocally {
            verifyDeviceBindingInBackground(for: plan)
            return true
        }

        // First-time or post-unbind connection: synchronously bind HWID to enforce per-plan deviceLimit.
        do {
            _ = try await accountStore.bindCurrentDevice(to: plan.membershipId)
            return true
        } catch AurelixServiceError.deviceLimitExceeded {
            lastErrorNotice = .deviceLimitExceeded(planName: plan.planName, limit: plan.effectiveDeviceLimit)
            return false
        } catch AurelixServiceError.membershipInactive {
            lastErrorNotice = .planInactive
            return false
        } catch AurelixServiceError.httpError(let statusCode, _, _) where statusCode == 404 {
            // Backward compatibility while Control is rolling out POST /v1/client/devices
            return true
        } catch {
            lastErrorNotice = AppNoticeMapper.map(error)
            return false
        }
    }

    private func verifyDeviceBindingInBackground(for plan: SubscriptionPlan) {
        backgroundBindTask?.cancel()
        backgroundBindTask = Task { [weak self] in
            guard let self else { return }
            do {
                _ = try await self.accountStore.bindCurrentDevice(to: plan.membershipId)
            } catch AurelixServiceError.deviceLimitExceeded {
                guard !Task.isCancelled,
                      self.systemProxyEnabled || self.tunModeEnabled || self.lifecycleState.isRunning else {
                    return
                }
                await self.disconnectDueToPolicy(
                    .deviceLimitExceeded(planName: plan.planName, limit: plan.effectiveDeviceLimit)
                )
            } catch AurelixServiceError.membershipInactive {
                guard !Task.isCancelled,
                      self.systemProxyEnabled || self.tunModeEnabled || self.lifecycleState.isRunning else {
                    return
                }
                await self.disconnectDueToPolicy(.autoDisconnectedPlanExpired)
            } catch {
                // Transient network glitches are ignored; the 30s connection guard continues to enforce policy.
            }
        }
    }

    // MARK: - Foreground Sync & Active Connection Guard (Remote Kick Enforcement)

    /// Called when the app returns to the foreground (e.g. after unbinding a device on the web portal).
    public func handleAppDidBecomeActive() async {
        refreshHelperStatus()
        Task { [weak self] in
            await self?.verifyHelperStatus()
        }
        guard accountStore.isAuthenticated else { return }

        if let lastRefresh = accountStore.lastAccountRefreshAt,
           Date().timeIntervalSince(lastRefresh) < Self.foregroundSyncMinIntervalSeconds {
            return
        }

        if systemProxyEnabled || tunModeEnabled {
            await enforceActiveConnectionPolicy()
        } else {
            _ = await accountStore.refreshAccountAndDevices(silent: true)
        }
    }

    private func syncConnectionGuardLifecycle() {
        if (systemProxyEnabled || tunModeEnabled) && accountStore.isAuthenticated {
            startConnectionGuardIfNeeded()
        } else {
            stopConnectionGuard()
        }
    }

    private func startConnectionGuardIfNeeded() {
        guard connectionGuardTask == nil else { return }
        connectionGuardTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Self.connectionGuardIntervalSeconds))
                guard !Task.isCancelled else { break }
                await self?.enforceActiveConnectionPolicy()
            }
        }
    }

    private func stopConnectionGuard() {
        connectionGuardTask?.cancel()
        connectionGuardTask = nil
    }

    /// Authoritatively checks whether the active connection is still permitted by Control
    /// (current device still bound, account active, plan active & unexpired, traffic not exhausted).
    /// Transient network errors are ignored so users are never falsely disconnected.
    private func enforceActiveConnectionPolicy() async {
        guard accountStore.isAuthenticated, (systemProxyEnabled || tunModeEnabled) else {
            stopConnectionGuard()
            return
        }

        let refreshed = await accountStore.refreshAccountAndDevices(silent: true)
        guard refreshed else { return }

        await evaluateActiveConnectionPolicyNow()
    }

    /// Evaluates the currently cached `accountStore` state against active connection policy
    /// (called after heartbeat refresh or manual Refresh button).
    public func evaluateActiveConnectionPolicyNow() async {
        guard accountStore.isAuthenticated, (systemProxyEnabled || tunModeEnabled) else {
            return
        }

        guard let summary = accountStore.accountSummary else { return }

        if summary.user.status.lowercased() != "active" {
            await disconnectDueToPolicy(.autoDisconnectedAccountDisabled)
            return
        }

        guard let plan = accountStore.activeMembershipPlan,
              plan.isActive,
              plan.expiresAt > Date() else {
            if let exhaustedPlan = summary.memberships.first(where: { $0.isQuotaExhausted && $0.expiresAt > Date() }) {
                await disconnectDueToPolicy(.autoDisconnectedQuotaExhausted(planName: exhaustedPlan.planName))
            } else {
                await disconnectDueToPolicy(.autoDisconnectedPlanExpired)
            }
            return
        }

        if let total = plan.monthlyTrafficBytes, total > 0 {
            let used = plan.usage?.billedTotalBytes ?? plan.usedTrafficBytes ?? 0
            if used >= total,
               let traffic = accountStore.trafficAccount,
               traffic.balanceBytes <= 0 {
                await disconnectDueToPolicy(.autoDisconnectedQuotaExhausted(planName: plan.planName))
                return
            }
        }

        // Verify this Mac is still bound to the active plan (remote kick detection).
        let planDevices = accountStore.devices(for: plan.membershipId)
        let isExplicitlyZero = (plan.boundDeviceCount == 0)
        if isExplicitlyZero || !planDevices.contains(where: \.isCurrent) {
            await disconnectDueToPolicy(.autoDisconnectedDeviceUnbound(planName: plan.planName))
            return
        }
    }

    private func disconnectDueToPolicy(_ notice: AppNotice) async {
        logStore.append(level: "warning", message: "Auto-disconnected due to policy: \(notice)")
        // Detach the heartbeat task first, then perform the full teardown in an uncancelled
        // MainActor task so turning off System Proxy never cancels TUN or kernel shutdown.
        stopConnectionGuard()

        await Task { @MainActor in
            if systemProxyEnabled {
                await setSystemProxyEnabled(false, persistPreference: false)
            }
            if tunModeEnabled {
                await setTunModeEnabled(false, persistPreference: false)
            }
            if lifecycleState.isRunning {
                await stopKernel()
            }
            lastErrorNotice = notice
        }.value
    }

    /// Safely disconnects System Proxy / TUN and stops the kernel before signing out,
    /// ensuring the user is never left offline or running an unauthenticated session.
    public func signOutAndDisconnect() async {
        if lifecycleState.isRunning || systemProxyEnabled || tunModeEnabled {
            await stopKernel()
        }
        await accountStore.signOut()
    }

    /// Invoked whenever `accountStore` loses authentication (`unauthorized` / `tokenReuseDetected`).
    /// Tears down System Proxy, TUN DNS, and Mihomo in an uncancelled task while preserving
    /// the user's remembered System Proxy / TUN preferences for when they sign back in.
    private func handleSessionInvalidated() async {
        stopConnectionGuard()
        guard lifecycleState.isRunning || systemProxyEnabled || tunModeEnabled else {
            return
        }
        logStore.append(
            level: "warning",
            message: "Session invalidated; disconnecting active System Proxy / TUN and stopping kernel."
        )
        await Task { @MainActor in
            if systemProxyEnabled {
                await setSystemProxyEnabled(false, persistPreference: false)
            }
            if tunModeEnabled {
                await setTunModeEnabled(false, persistPreference: false)
            }
            if lifecycleState.isRunning {
                await stopKernel()
            }
        }.value
    }

    public func setAllowLan(_ enabled: Bool) async {
        allowLan = enabled
        guard lifecycleState.isRunning else { return }
        do {
            try await activeMihomoClient.patchConfigs(MihomoConfigPatch(allowLan: enabled))
            logStore.append(level: "info", message: "Updated Allow LAN to \(enabled ? "enabled" : "disabled").")
        } catch {
            lastErrorNotice = AppNoticeMapper.map(error)
        }
    }

    public func setLogLevel(_ level: String) async {
        logLevel = level
        guard lifecycleState.isRunning else { return }
        do {
            try await activeMihomoClient.patchConfigs(MihomoConfigPatch(logLevel: level))
            logStore.startStreaming(using: activeMihomoClient, level: level)
            logStore.append(level: "info", message: "Updated log level to '\(level)'.")
        } catch {
            lastErrorNotice = AppNoticeMapper.map(error)
        }
    }

    public func setMixedPort(_ port: Int) async {
        guard AppDefaults.Network.validPortRange.contains(port) else {
            lastErrorNotice = .invalidPortRange
            return
        }
        mixedPort = port
        guard lifecycleState.isRunning else { return }
        do {
            try await activeMihomoClient.patchConfigs(MihomoConfigPatch(mixedPort: port))
            if systemProxyEnabled {
                try await systemProxyManager.enable(host: AppDefaults.Network.loopbackHost, port: port)
            }
            logStore.append(level: "info", message: "Updated mixed port to \(port).")
        } catch {
            lastErrorNotice = AppNoticeMapper.map(error)
        }
    }

    public func refreshLaunchAtLoginStatus() {
        launchAtLoginEnabled = (SMAppService.mainApp.status == .enabled)
    }

    public func setLaunchAtLogin(_ enabled: Bool) {
        lastErrorNotice = nil
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            refreshLaunchAtLoginStatus()
        } catch {
            lastErrorNotice = .launchAtLoginFailed(detail: error.localizedDescription)
            refreshLaunchAtLoginStatus()
        }
    }

    // MARK: - Internals

    private func loadOfflineProxiesFromActiveProfile() {
        guard let url = activeSourceProfileURL,
              let yaml = try? String(contentsOf: url, encoding: .utf8) else {
            return
        }
        proxyStore.loadFromYAML(yaml)
    }

    private func prepareRuntimeConfig(
        tunEnabled: Bool? = nil,
        includeTunConfig: Bool? = nil,
        socketPath: String? = nil
    ) throws {
        let effectiveTun = tunEnabled ?? tunModeEnabled
        let effectiveIncludeTun = includeTunConfig ?? (effectiveTun || isRunningPrivilegedKernel)
        let effectiveSocket = socketPath ?? ((effectiveIncludeTun || isRunningPrivilegedKernel) ? paths.privilegedSocketPath : paths.userSocketPath)
        let options = MihomoRuntimeOptions(
            mixedPort: mixedPort,
            allowLan: allowLan,
            mode: proxyMode,
            logLevel: logLevel,
            socketPath: effectiveSocket,
            tunEnabled: effectiveTun,
            includeTunConfig: effectiveIncludeTun,
            customRules: ruleStore.rules
        )

        let runtimeYAML: String
        if let profileURL = activeSourceProfileURL,
           let source = try? String(contentsOf: profileURL, encoding: .utf8) {
            runtimeYAML = try MihomoConfigBuilder.buildRuntimeConfig(from: source, options: options)
        } else {
            runtimeYAML = MihomoConfigBuilder.minimalBootstrapConfig(options: options)
        }

        try runtimeYAML.write(to: paths.runtimeConfigFile, atomically: true, encoding: .utf8)
    }

    private func waitForKernelReady(
        client: MihomoClient,
        timeout: TimeInterval = AppDefaults.Timing.kernelReadinessTimeoutSeconds
    ) async throws -> MihomoVersion {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let version = try? await client.getVersion(
                timeout: AppDefaults.Timing.kernelReadinessProbeTimeoutSeconds
            ) {
                return version
            }
            try await Task.sleep(nanoseconds: AppDefaults.Timing.kernelPollIntervalNanoseconds)
        }
        throw AurelixError.kernelNotReady
    }

    private func handleUnexpectedKernelExit(exitCode: Int32) async {
        trafficStore.stopStreaming()
        connectionStore.stopStreaming()
        logStore.stopStreaming()
        lifecycleState = .failed("Mihomo exited unexpectedly (code \(exitCode)).")
        logStore.append(level: "error", message: "Mihomo exited unexpectedly with code \(exitCode).")

        if systemProxyEnabled {
            await setSystemProxyEnabled(false)
            logStore.append(level: "warning", message: "Auto-disabled system proxy after kernel crash to preserve connectivity.")
        }
    }
}
