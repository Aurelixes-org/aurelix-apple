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
    @Published public private(set) var mixedPort: Int = 7890
    @Published public private(set) var allowLan = false
    @Published public private(set) var logLevel: String = "info"
    @Published public private(set) var launchAtLoginEnabled = false
    @Published public private(set) var activeProfileName: String = "Bootstrap (No profile imported)"
    @Published public private(set) var lastErrorMessage: String?
    @Published public private(set) var recoveredStaleProxyOnLaunch = false

    public var tunHelperInstalled: Bool {
        helperInstallState == .enabled
    }

    public let trafficStore = TrafficStore()
    public let connectionStore = ConnectionStore()
    public let logStore = LogStore()
    public let proxyStore = ProxyStore()
    public let accountStore: AccountStore

    public let paths: AppPaths
    private let processManager: MihomoProcessManager
    private let userMihomoClient: MihomoClient
    private let privilegedMihomoClient: MihomoClient
    private let helperClient: PrivilegedHelperClient
    private let helperServiceManager: HelperServiceManager
    private let systemProxyManager: SystemProxyManager
    private var activeSourceProfileURL: URL?

    private var activeMihomoClient: MihomoClient {
        tunModeEnabled ? privilegedMihomoClient : userMihomoClient
    }

    public init(paths: AppPaths = .default) {
        self.paths = paths
        self.processManager = MihomoProcessManager(paths: paths)
        self.userMihomoClient = MihomoClient(socketPath: paths.userSocketPath)
        self.privilegedMihomoClient = MihomoClient(socketPath: paths.privilegedSocketPath)
        self.helperClient = PrivilegedHelperClient(socketPath: paths.helperSocketPath)
        self.helperServiceManager = HelperServiceManager()
        self.systemProxyManager = SystemProxyManager(paths: paths)
        self.accountStore = AccountStore(paths: paths)
    }

    public func bootstrapOnLaunch() async {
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

        await accountStore.bootstrap()
        refreshLaunchAtLoginStatus()
        refreshHelperStatus()

        if let active = accountStore.activeProfile {
            activeSourceProfileURL = await accountStore.profileManager.fileURL(for: active)
            activeProfileName = active.name
        }
    }

    public func startKernel() async {
        guard !lifecycleState.isRunning else { return }
        lastErrorMessage = nil
        lifecycleState = .starting

        do {
            try paths.ensureDirectoriesExist()
            try prepareRuntimeConfig()

            let version = try await processManager.start(runtimeConfigPath: paths.runtimeConfigFile)
            lifecycleState = .running(mode: .user, version: version.version)
            logStore.append(level: "info", message: "Mihomo \(version.version) started on UDS \(paths.userSocketPath)")

            trafficStore.startStreaming(using: activeMihomoClient)
            logStore.startStreaming(using: activeMihomoClient, level: logLevel)
            try? await proxyStore.refresh(using: activeMihomoClient)
        } catch {
            lifecycleState = .failed(error.localizedDescription)
            lastErrorMessage = error.localizedDescription
            logStore.append(level: "error", message: error.localizedDescription)
        }
    }

    public func stopKernel() async {
        lifecycleState = .stopping
        if systemProxyEnabled {
            await setSystemProxyEnabled(false)
        }
        trafficStore.stopStreaming()
        connectionStore.stopStreaming()
        connectionStore.clear()
        logStore.stopStreaming()
        proxyStore.clear()
        if tunModeEnabled {
            _ = try? await helperClient.stopMihomo()
            tunModeEnabled = false
        }
        await processManager.stop()
        lifecycleState = .stopped
        logStore.append(level: "info", message: "Mihomo stopped.")
    }

    public func setSystemProxyEnabled(_ enable: Bool) async {
        lastErrorMessage = nil
        do {
            if enable {
                if !lifecycleState.isRunning {
                    await startKernel()
                    guard lifecycleState.isRunning else { return }
                }
                try await systemProxyManager.enable(host: "127.0.0.1", port: mixedPort)
                systemProxyEnabled = true
                logStore.append(level: "info", message: "System proxy enabled (127.0.0.1:\(mixedPort)).")
            } else {
                try await systemProxyManager.disable()
                systemProxyEnabled = false
                logStore.append(level: "info", message: "System proxy disabled and restored from snapshot.")
            }
        } catch {
            lastErrorMessage = error.localizedDescription
            logStore.append(level: "error", message: error.localizedDescription)
        }
    }

    public func setProxyMode(_ mode: ProxyMode) async {
        lastErrorMessage = nil
        proxyMode = mode
        guard lifecycleState.isRunning else { return }
        do {
            try await activeMihomoClient.patchConfigs(MihomoConfigPatch(mode: mode))
            logStore.append(level: "info", message: "Switched routing mode to \(mode.displayName).")
        } catch {
            lastErrorMessage = error.localizedDescription
            logStore.append(level: "error", message: error.localizedDescription)
        }
    }

    public func importYAMLContent(_ yaml: String, name: String) async {
        lastErrorMessage = nil
        await accountStore.importLocalYAML(yaml, name: name)
        if let err = accountStore.lastErrorMessage {
            lastErrorMessage = err
            logStore.append(level: "error", message: err)
        }
    }

    public func importSubscriptionURL(_ urlString: String) async {
        lastErrorMessage = nil
        await accountStore.importSubscriptionURL(urlString)
        if let err = accountStore.lastErrorMessage {
            lastErrorMessage = err
            logStore.append(level: "error", message: err)
        }
    }

    private func applyActivatedProfile(_ profile: StoredProfile, contentChanged: Bool) async {
        lastErrorMessage = nil
        let fileURL = await accountStore.profileManager.fileURL(for: profile)
        activeSourceProfileURL = fileURL
        activeProfileName = profile.name

        guard contentChanged else {
            logStore.append(level: "info", message: "Profile '\(profile.name)' is already up to date (304 Not Modified).")
            return
        }

        do {
            try prepareRuntimeConfig()
            if lifecycleState.isRunning {
                lifecycleState = .reloading
                try await activeMihomoClient.reloadConfig(path: paths.runtimeConfigFile.path, force: true)
                let version = try await activeMihomoClient.getVersion()
                let execMode: KernelExecutionMode = tunModeEnabled ? .privileged : .user
                lifecycleState = .running(mode: execMode, version: version.version)
                try await proxyStore.refresh(using: activeMihomoClient)
                logStore.append(level: "info", message: "Hot-reloaded profile '\(profile.name)'.")
            } else {
                await startKernel()
            }
        } catch {
            lastErrorMessage = error.localizedDescription
            logStore.append(level: "error", message: error.localizedDescription)
        }
    }

    public func refreshProxies() async {
        guard lifecycleState.isRunning else { return }
        do {
            try await proxyStore.refresh(using: activeMihomoClient)
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    public func selectProxy(_ proxyName: String, in groupName: String) async {
        guard lifecycleState.isRunning else { return }
        do {
            try await proxyStore.select(proxy: proxyName, in: groupName, using: activeMihomoClient)
            logStore.append(level: "info", message: "Selected '\(proxyName)' in group '\(groupName)'.")
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    public func testGroupDelay(_ groupName: String) async {
        guard lifecycleState.isRunning else { return }
        do {
            try await proxyStore.testGroupDelay(group: groupName, using: activeMihomoClient)
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    public func testProxyDelay(_ proxyName: String) async {
        guard lifecycleState.isRunning else { return }
        do {
            try await proxyStore.testProxyDelay(name: proxyName, using: activeMihomoClient)
        } catch {
            lastErrorMessage = error.localizedDescription
        }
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
            lastErrorMessage = error.localizedDescription
        }
    }

    public func closeAllConnections() async {
        guard lifecycleState.isRunning else { return }
        do {
            try await connectionStore.closeAll(using: activeMihomoClient)
            logStore.append(level: "info", message: "Closed all active connections.")
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    // MARK: - Privileged TUN Mode & Helper Management

    public func refreshHelperStatus() {
        helperInstallState = helperServiceManager.status()
    }

    public func installHelper() {
        lastErrorMessage = nil
        do {
            helperInstallState = try helperServiceManager.register()
            if helperInstallState == .requiresApproval {
                helperServiceManager.openSystemSettingsLoginItems()
            }
            logStore.append(level: "info", message: "Privileged Helper status: \(helperInstallState.displayName)")
        } catch {
            lastErrorMessage = "Failed to install Privileged Helper: \(error.localizedDescription)"
            refreshHelperStatus()
        }
    }

    public func uninstallHelper() async {
        lastErrorMessage = nil
        if tunModeEnabled {
            await setTunModeEnabled(false)
        }
        do {
            helperInstallState = try await helperServiceManager.unregister()
            logStore.append(level: "info", message: "Uninstalled Privileged Helper.")
        } catch {
            lastErrorMessage = "Failed to uninstall Privileged Helper: \(error.localizedDescription)"
            refreshHelperStatus()
        }
    }

    public func openHelperSystemSettings() {
        helperServiceManager.openSystemSettingsLoginItems()
    }

    public func setTunModeEnabled(_ enable: Bool) async {
        lastErrorMessage = nil
        if enable {
            refreshHelperStatus()
            guard helperInstallState == .enabled else {
                lastErrorMessage = "TUN Mode requires the Privileged Helper to be installed and approved in Settings."
                return
            }
            guard let binaryURL = AppPaths.resolveMihomoBinaryURL() else {
                lastErrorMessage = AurelixError.mihomoBinaryNotFound.localizedDescription
                return
            }

            lifecycleState = .starting
            trafficStore.stopStreaming()
            connectionStore.stopStreaming()
            logStore.stopStreaming()
            await processManager.stop()

            do {
                try paths.ensureDirectoriesExist()
                try prepareRuntimeConfig(tunEnabled: true, socketPath: paths.privilegedSocketPath)

                _ = try await helperClient.startMihomo(
                    binaryPath: binaryURL.path,
                    configPath: paths.runtimeConfigFile.path,
                    workingDirectory: paths.applicationSupportDirectory.path,
                    mihomoSocketPath: paths.privilegedSocketPath
                )

                let version = try await waitForPrivilegedKernelReady()
                tunModeEnabled = true
                lifecycleState = .running(mode: .privileged, version: version.version)
                logStore.append(level: "info", message: "Mihomo \(version.version) started in Privileged TUN mode.")

                trafficStore.startStreaming(using: privilegedMihomoClient)
                logStore.startStreaming(using: privilegedMihomoClient, level: logLevel)
                try? await proxyStore.refresh(using: privilegedMihomoClient)
            } catch {
                tunModeEnabled = false
                lifecycleState = .failed(error.localizedDescription)
                lastErrorMessage = error.localizedDescription
                logStore.append(level: "error", message: error.localizedDescription)
            }
        } else {
            guard tunModeEnabled else { return }
            lifecycleState = .stopping
            trafficStore.stopStreaming()
            connectionStore.stopStreaming()
            logStore.stopStreaming()
            proxyStore.clear()
            _ = try? await helperClient.stopMihomo()
            tunModeEnabled = false
            lifecycleState = .stopped
            logStore.append(level: "info", message: "Disabled Privileged TUN mode.")

            if systemProxyEnabled {
                await startKernel()
            }
        }
    }

    public func toggleQuickConnect() async {
        await setSystemProxyEnabled(!systemProxyEnabled)
    }

    /// Safely disconnects System Proxy / TUN and stops the kernel before signing out,
    /// ensuring the user is never left offline or running an unauthenticated session.
    public func signOutAndDisconnect() async {
        if lifecycleState.isRunning || systemProxyEnabled || tunModeEnabled {
            await stopKernel()
        }
        await accountStore.signOut()
    }

    public func setAllowLan(_ enabled: Bool) async {
        allowLan = enabled
        guard lifecycleState.isRunning else { return }
        do {
            try await activeMihomoClient.patchConfigs(MihomoConfigPatch(allowLan: enabled))
            logStore.append(level: "info", message: "Updated Allow LAN to \(enabled ? "enabled" : "disabled").")
        } catch {
            lastErrorMessage = error.localizedDescription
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
            lastErrorMessage = error.localizedDescription
        }
    }

    public func setMixedPort(_ port: Int) async {
        guard (1024...65535).contains(port) else {
            lastErrorMessage = "Port must be between 1024 and 65535."
            return
        }
        mixedPort = port
        guard lifecycleState.isRunning else { return }
        do {
            try await activeMihomoClient.patchConfigs(MihomoConfigPatch(mixedPort: port))
            if systemProxyEnabled {
                try await systemProxyManager.enable(host: "127.0.0.1", port: port)
            }
            logStore.append(level: "info", message: "Updated mixed port to \(port).")
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    public func refreshLaunchAtLoginStatus() {
        launchAtLoginEnabled = (SMAppService.mainApp.status == .enabled)
    }

    public func setLaunchAtLogin(_ enabled: Bool) {
        lastErrorMessage = nil
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            refreshLaunchAtLoginStatus()
        } catch {
            lastErrorMessage = "Launch at Login update failed: \(error.localizedDescription)"
            refreshLaunchAtLoginStatus()
        }
    }

    // MARK: - Internals

    private func prepareRuntimeConfig(
        tunEnabled: Bool? = nil,
        socketPath: String? = nil
    ) throws {
        let effectiveTun = tunEnabled ?? tunModeEnabled
        let effectiveSocket = socketPath ?? (effectiveTun ? paths.privilegedSocketPath : paths.userSocketPath)
        let options = MihomoRuntimeOptions(
            mixedPort: mixedPort,
            allowLan: allowLan,
            mode: proxyMode,
            logLevel: logLevel,
            socketPath: effectiveSocket,
            tunEnabled: effectiveTun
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

    private func waitForPrivilegedKernelReady(timeout: TimeInterval = 6.0) async throws -> MihomoVersion {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let version = try? await privilegedMihomoClient.getVersion() {
                return version
            }
            try await Task.sleep(nanoseconds: 150_000_000)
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
