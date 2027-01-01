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
                .onAppear {
                    AppDelegate.activateRegularPolicy()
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
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let isActive = appStore.systemProxyEnabled || appStore.tunModeEnabled
        Group {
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
        .onReceive(NotificationCenter.default.publisher(for: .aurelixOpenMainWindowRequested)) { _ in
            AppDelegate.activateRegularPolicy()
            openWindow(id: "main")
            DispatchQueue.main.async {
                NSApp.activate(ignoringOtherApps: true)
            }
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
                openMainWindow()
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

        Divider()

        Toggle(i18n.text(.menuSystemProxy), isOn: Binding(
            get: { appStore.systemProxyEnabled },
            set: { enabled in
                Task { await appStore.setSystemProxyEnabled(enabled) }
            }
        ))

        Toggle(i18n.text(.menuEnhancedMode), isOn: Binding(
            get: { appStore.tunModeEnabled },
            set: { enabled in
                Task { await appStore.setTunModeEnabled(enabled) }
            }
        ))
        .disabled(!appStore.tunHelperInstalled && !appStore.tunModeEnabled)

        if appStore.helperUpdateRequired {
            Button(i18n.text(.menuUpdateHelper)) {
                Task { _ = await appStore.installHelper() }
            }
        }

        Menu(i18n.format(.menuRoutingModeFormat, localizedProxyMode(appStore.proxyMode))) {
            Picker("", selection: Binding(
                get: { appStore.proxyMode },
                set: { newMode in
                    Task { await appStore.setProxyMode(newMode) }
                }
            )) {
                ForEach(ProxyMode.allCases) { mode in
                    Text(localizedProxyMode(mode)).tag(mode)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        }

        // Favorite Nodes (or primary group quick switch, available even before connecting)
        if !proxyStore.favoriteNodes.isEmpty {
            Divider()

            let activeFavID = proxyStore.favoriteNodes.first { fav in
                proxyStore.groups.first(where: { $0.name == fav.groupName })?.now == fav.proxyName
            }?.id ?? ""

            Menu(i18n.text(.menuFavoriteNodes)) {
                Picker("", selection: Binding(
                    get: { activeFavID },
                    set: { selectedID in
                        guard let fav = proxyStore.favoriteNodes.first(where: { $0.id == selectedID }) else { return }
                        Task { await appStore.selectProxy(fav.proxyName, in: fav.groupName) }
                    }
                )) {
                    ForEach(proxyStore.favoriteNodes) { fav in
                        let displayFav = ProxyRegionFlag.displayName(for: fav.proxyName)
                        Text("\(displayFav) (\(fav.groupName))").tag(fav.id)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
        } else if let primaryGroup = proxyStore.groups.first, let nodes = primaryGroup.all, !nodes.isEmpty {
            Divider()

            Menu(i18n.format(.menuQuickNodeFormat, primaryGroup.name)) {
                Picker("", selection: Binding(
                    get: { primaryGroup.now ?? "" },
                    set: { selectedNode in
                        guard !selectedNode.isEmpty else { return }
                        Task { await appStore.selectProxy(selectedNode, in: primaryGroup.name) }
                    }
                )) {
                    ForEach(nodes.prefix(15), id: \.self) { nodeName in
                        Text(ProxyRegionFlag.displayName(for: nodeName)).tag(nodeName)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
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
            openMainWindow()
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

    private func openMainWindow() {
        AppDelegate.activateRegularPolicy()
        openWindow(id: "main")
        DispatchQueue.main.async {
            NSApp.activate(ignoringOtherApps: true)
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
