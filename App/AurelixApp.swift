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

    var body: some Scene {
        Window("Aurelix", id: "main") {
            RootGateView(appStore: appStore, accountStore: appStore.accountStore)
                .environmentObject(updaterController)
                .environmentObject(i18n)
                .background(WindowAppearanceBridge(preference: appearancePreference))
                .frame(minWidth: 900, minHeight: 600)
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
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    Task {
                        await appStore.handleAppDidBecomeActive()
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
            if accountStore.isRestoringSession {
                SessionRestoreSplashView()
            } else if accountStore.isAuthenticated {
                MainWindowView(appStore: appStore)
            } else {
                LoginView(accountStore: accountStore)
            }
        }
        .animation(.easeInOut(duration: 0.18), value: accountStore.isRestoringSession)
        .animation(.easeInOut(duration: 0.18), value: accountStore.isAuthenticated)
    }
}

private struct SessionRestoreSplashView: View {
    @EnvironmentObject private var i18n: I18nStore

    var body: some View {
        ZStack {
            AurelixTheme.canvas
                .ignoresSafeArea()

            VStack(spacing: 16) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(AurelixTheme.surfaceElevated)
                        .frame(width: 56, height: 56)
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(AurelixTheme.ruleStrong, lineWidth: 1)
                        )
                    AurelixMarkShape()
                        .fill(AurelixTheme.accent)
                        .frame(width: 30, height: 30)
                }

                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text(i18n.text(.loginRestoringSession))
                        .font(.system(size: 13))
                        .foregroundStyle(AurelixTheme.inkSecondary)
                }
            }
        }
    }
}

private struct MenuBarLabelView: View {
    @ObservedObject var appStore: AppStore
    @ObservedObject var trafficStore: TrafficStore

    var body: some View {
        let isActive = appStore.systemProxyEnabled || appStore.tunModeEnabled
        if isActive {
            Image(nsImage: Self.renderCompositeMenuBarImage(
                symbolName: "network.badge.shield.half.filled",
                top: trafficStore.menuBarUpload,
                bottom: trafficStore.menuBarDownload
            ))
        } else {
            Image(systemName: "network")
        }
    }

    /// Renders both the status icon and the fixed-width, right-aligned 2-line speed readout
    /// into a SINGLE template NSImage so macOS MenuBarExtra(.menu) always displays both without
    /// dropping the second image or shifting horizontally when speeds fluctuate.
    private static func renderCompositeMenuBarImage(
        symbolName: String,
        top: String,
        bottom: String
    ) -> NSImage {
        let iconWidth: CGFloat = 16
        let gap: CGFloat = 2
        let textWidth: CGFloat = 38
        let totalWidth = iconWidth + gap + textWidth
        let height: CGFloat = 22

        let image = NSImage(size: NSSize(width: totalWidth, height: height), flipped: false) { _ in
            // 1. Draw SF Symbol icon centered vertically on the left
            if let symbol = NSImage(systemSymbolName: symbolName, accessibilityDescription: "Aurelix") {
                let cfg = NSImage.SymbolConfiguration(pointSize: 13.5, weight: .regular)
                let configured = symbol.withSymbolConfiguration(cfg) ?? symbol
                let symSize = configured.size
                let symRect = NSRect(
                    x: (iconWidth - symSize.width) * 0.5,
                    y: (height - symSize.height) * 0.5,
                    width: symSize.width,
                    height: symSize.height
                )
                configured.draw(in: symRect)
            }

            // 2. Draw stacked upload (top) & download (bottom) rates right-aligned in fixed box
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .right
            paragraph.lineBreakMode = .byClipping

            let font = NSFont.monospacedDigitSystemFont(ofSize: 8.5, weight: .medium)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: NSColor.black,
                .paragraphStyle: paragraph,
            ]

            let textX = iconWidth + gap
            let topRect = NSRect(x: textX, y: 10.5, width: textWidth, height: 10)
            let bottomRect = NSRect(x: textX, y: 1.5, width: textWidth, height: 10)
            (top as NSString).draw(in: topRect, withAttributes: attrs)
            (bottom as NSString).draw(in: bottomRect, withAttributes: attrs)
            return true
        }
        image.isTemplate = true
        return image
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

        // Active Membership / Plan sync
        let activeMemberships = (accountStore.accountSummary?.memberships ?? []).filter(\.isActive)
        if !activeMemberships.isEmpty {
            Menu(i18n.text(.menuPlanPrefix)) {
                ForEach(activeMemberships) { plan in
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

        // Favorite Nodes (or primary group quick switch, available even before connecting)
        if !proxyStore.favoriteNodes.isEmpty {
                Menu(i18n.text(.menuFavoriteNodes)) {
                    ForEach(proxyStore.favoriteNodes) { fav in
                        let current = proxyStore.groups.first(where: { $0.name == fav.groupName })?.now
                        let displayFav = ProxyRegionFlag.displayName(for: fav.proxyName)
                        Button {
                            Task { await appStore.selectProxy(fav.proxyName, in: fav.groupName) }
                        } label: {
                            if current == fav.proxyName {
                                Label("\(displayFav) (\(fav.groupName))", systemImage: "checkmark")
                            } else {
                                Text("\(displayFav) (\(fav.groupName))")
                            }
                        }
                    }
                }
            } else if let primaryGroup = proxyStore.groups.first, let nodes = primaryGroup.all, !nodes.isEmpty {
                Menu(i18n.format(.menuQuickNodeFormat, primaryGroup.name)) {
                    ForEach(nodes.prefix(15), id: \.self) { nodeName in
                        let displayNode = ProxyRegionFlag.displayName(for: nodeName)
                        Button {
                            Task { await appStore.selectProxy(nodeName, in: primaryGroup.name) }
                        } label: {
                            if primaryGroup.now == nodeName {
                                Label(displayNode, systemImage: "checkmark")
                            } else {
                                Text(displayNode)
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
        case .running:
            return i18n.text(.lifecycleRunningFormat)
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
