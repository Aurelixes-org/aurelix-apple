import AppState
import AurelixService
import AurelixShared
import SwiftUI

@main
struct AurelixApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var appStore = AppStore()
    @StateObject private var updaterController = SparkleUpdaterController()
    @StateObject private var i18n = I18nStore()
    @AppStorage("aurelix.ui.appearance") private var appearanceRaw = VantageAppearancePreference.dark.rawValue

    private var appearancePreference: VantageAppearancePreference {
        VantageAppearancePreference(rawValue: appearanceRaw) ?? .dark
    }

    private func applyAppAppearance(_ pref: VantageAppearancePreference) {
        switch pref {
        case .dark:
            NSApp.appearance = NSAppearance(named: .darkAqua)
        case .light:
            NSApp.appearance = NSAppearance(named: .aqua)
        case .system:
            NSApp.appearance = nil
        }
    }

    var body: some Scene {
        WindowGroup("Aurelix", id: "main") {
            RootGateView(appStore: appStore, accountStore: appStore.accountStore)
                .environmentObject(updaterController)
                .environmentObject(i18n)
                .preferredColorScheme(appearancePreference.colorScheme)
                .frame(minWidth: 900, minHeight: 600)
                .onAppear {
                    applyAppAppearance(appearancePreference)
                }
                .onChange(of: appearanceRaw) { _ in
                    applyAppAppearance(appearancePreference)
                }
                .task {
                    await appStore.bootstrapOnLaunch()
                }
                .onReceive(NotificationCenter.default.publisher(for: .aurelixDeepLinkReceived)) { notification in
                    if let url = notification.object as? URL {
                        Task {
                            await appStore.accountStore.handleDeepLink(url)
                        }
                    }
                }
        }

        MenuBarExtra {
            MenuBarContentView(
                appStore: appStore,
                accountStore: appStore.accountStore,
                proxyStore: appStore.proxyStore,
                updaterController: updaterController,
                i18n: i18n
            )
        } label: {
            MenuBarLabelView(
                appStore: appStore,
                trafficStore: appStore.trafficStore
            )
        }
        .menuBarExtraStyle(.menu)
    }
}

private struct RootGateView: View {
    @ObservedObject var appStore: AppStore
    @ObservedObject var accountStore: AccountStore

    var body: some View {
        Group {
            if accountStore.isAuthenticated {
                MainWindowView(appStore: appStore)
            } else {
                LoginView(accountStore: accountStore)
            }
        }
        .animation(.easeInOut(duration: 0.18), value: accountStore.isAuthenticated)
    }
}

private struct MenuBarLabelView: View {
    @ObservedObject var appStore: AppStore
    @ObservedObject var trafficStore: TrafficStore

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: appStore.systemProxyEnabled ? "network.badge.shield.half.filled" : "network")
            if appStore.lifecycleState.isRunning {
                Text(trafficStore.menuBarSummary)
                    .monospacedDigit()
            }
        }
    }
}

private struct MenuBarContentView: View {
    @ObservedObject var appStore: AppStore
    @ObservedObject var accountStore: AccountStore
    @ObservedObject var proxyStore: ProxyStore
    @ObservedObject var updaterController: SparkleUpdaterController
    @ObservedObject var i18n: I18nStore
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if !accountStore.isAuthenticated {
            Text(i18n.text(.menuSignInRequired))
            Divider()

            Button(i18n.text(.menuSignInAction)) {
                NSApp.activate(ignoringOtherApps: true)
                openWindow(id: "main")
            }

            Button(i18n.text(.menuCheckUpdates)) {
                updaterController.checkForUpdates()
            }
            .disabled(!updaterController.canCheckForUpdates)

            Divider()

            Button(i18n.text(.menuQuit)) {
                Task {
                    await appStore.stopKernel()
                    NSApp.terminate(nil)
                }
            }
        } else {
            authenticatedMenuContent
        }
    }

    @ViewBuilder
    private var authenticatedMenuContent: some View {
        Text("Aurelix • \(localizedStatus)")

        if let plan = accountStore.accountSummary?.primaryMembership {
            let name = (!i18n.isChinese && !(plan.planNameEn?.isEmpty ?? true))
                ? (plan.planNameEn ?? plan.planName)
                : plan.planName
            Text("\(i18n.text(.menuPlanPrefix)): \(name)")
        }

        Divider()

        Button {
            Task { await appStore.setSystemProxyEnabled(!appStore.systemProxyEnabled) }
        } label: {
            if appStore.systemProxyEnabled {
                Label(i18n.text(.menuSystemProxyActive), systemImage: "checkmark")
            } else {
                Text(i18n.text(.menuEnableSystemProxy))
            }
        }

        Button {
            Task { await appStore.setTunModeEnabled(!appStore.tunModeEnabled) }
        } label: {
            if appStore.tunModeEnabled {
                Label(i18n.text(.menuTunActive), systemImage: "checkmark")
            } else if appStore.tunHelperInstalled {
                Text(i18n.text(.menuEnableTun))
            } else {
                Text(i18n.text(.menuTunInstallHint))
            }
        }
        .disabled(!appStore.tunHelperInstalled && !appStore.tunModeEnabled)

        Menu(i18n.format(.menuRoutingModeFormat, localizedProxyMode(appStore.proxyMode))) {
            ForEach(ProxyMode.allCases) { mode in
                Button {
                    Task { await appStore.setProxyMode(mode) }
                } label: {
                    if appStore.proxyMode == mode {
                        Label(localizedProxyMode(mode), systemImage: "checkmark")
                    } else {
                        Text(localizedProxyMode(mode))
                    }
                }
            }
        }

        Divider()

        // Membership / Plan sync
        if let memberships = accountStore.accountSummary?.memberships, !memberships.isEmpty {
            Menu(i18n.text(.menuPlanPrefix)) {
                ForEach(memberships) { plan in
                    let name = (!i18n.isChinese && !(plan.planNameEn?.isEmpty ?? true))
                        ? (plan.planNameEn ?? plan.planName)
                        : plan.planName
                    Button(name) {
                        Task { await accountStore.syncMembershipSubscription(plan) }
                    }
                }
            }
        } else {
            Button(i18n.text(.menuSyncSubscription)) {
                Task { await accountStore.syncPrimaryMembershipSubscription() }
            }
        }

        // Favorite Nodes (or primary group quick switch)
        if appStore.lifecycleState.isRunning {
            if !proxyStore.favoriteNodes.isEmpty {
                Menu(i18n.text(.menuFavoriteNodes)) {
                    ForEach(proxyStore.favoriteNodes) { fav in
                        let current = proxyStore.groups.first(where: { $0.name == fav.groupName })?.now
                        Button {
                            Task { await appStore.selectProxy(fav.proxyName, in: fav.groupName) }
                        } label: {
                            if current == fav.proxyName {
                                Label("\(fav.proxyName) (\(fav.groupName))", systemImage: "checkmark")
                            } else {
                                Text("\(fav.proxyName) (\(fav.groupName))")
                            }
                        }
                    }
                }
            } else if let primaryGroup = proxyStore.groups.first, let nodes = primaryGroup.all, !nodes.isEmpty {
                Menu(i18n.format(.menuQuickNodeFormat, primaryGroup.name)) {
                    ForEach(nodes.prefix(15), id: \.self) { nodeName in
                        Button {
                            Task { await appStore.selectProxy(nodeName, in: primaryGroup.name) }
                        } label: {
                            if primaryGroup.now == nodeName {
                                Label(nodeName, systemImage: "checkmark")
                            } else {
                                Text(nodeName)
                            }
                        }
                    }
                }
            }
        }

        Divider()

        if appStore.lifecycleState.isRunning {
            Button(i18n.text(.menuStopKernel)) {
                Task { await appStore.stopKernel() }
            }
        } else {
            Button(i18n.text(.menuStartKernel)) {
                Task { await appStore.startKernel() }
            }
        }

        Button(i18n.text(.menuOpenWindow)) {
            NSApp.activate(ignoringOtherApps: true)
            openWindow(id: "main")
        }

        Button(i18n.text(.menuCheckUpdates)) {
            updaterController.checkForUpdates()
        }
        .disabled(!updaterController.canCheckForUpdates)

        Divider()

        Button(i18n.text(.menuQuit)) {
            Task {
                await appStore.stopKernel()
                NSApp.terminate(nil)
            }
        }
    }

    private var localizedStatus: String {
        switch appStore.lifecycleState {
        case .stopped: return i18n.text(.lifecycleStopped)
        case .starting: return i18n.text(.lifecycleStarting)
        case .running(let mode, let version):
            let modeLabel = mode == .privileged ? i18n.text(.execModePrivileged) : i18n.text(.execModeUser)
            return i18n.format(.lifecycleRunningFormat, modeLabel, version)
        case .reloading: return i18n.text(.lifecycleReloading)
        case .stopping: return i18n.text(.lifecycleStopping)
        case .failed(let msg): return "\(i18n.text(.lifecycleFailedPrefix)): \(msg)"
        }
    }

    private func localizedProxyMode(_ mode: ProxyMode) -> String {
        switch mode {
        case .rule: return i18n.text(.proxyModeRule)
        case .global: return i18n.text(.proxyModeGlobal)
        case .direct: return i18n.text(.proxyModeDirect)
        }
    }
}
