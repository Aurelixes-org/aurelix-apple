import AppKit
import AurelixShared
import Foundation
import MihomoCore
import PrivilegedHelperClient
import SystemProxyCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var signalSources: [DispatchSourceSignal] = []
    private var windowCloseObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let raw = UserDefaults.standard.string(forKey: "aurelix.ui.appearance") ?? VantageAppearancePreference.dark.rawValue
        let pref = VantageAppearancePreference(rawValue: raw) ?? .dark
        NSApp.appearance = pref.nsAppearance

        if let iconURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let iconImage = NSImage(contentsOf: iconURL) {
            NSApp.applicationIconImage = iconImage
        } else if let named = NSImage(named: "AppIcon") {
            NSApp.applicationIconImage = named
        }

        windowCloseObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.syncActivationPolicyForOpenWindows()
                }
            }
        }

        installSignalHandlers()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            Self.activateRegularPolicy()
            NotificationCenter.default.post(name: .aurelixOpenMainWindowRequested, object: nil)
        }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let windowCloseObserver {
            NotificationCenter.default.removeObserver(windowCloseObserver)
            self.windowCloseObserver = nil
        }
        Self.cleanupSynchronouslyOnExit()
    }

    static func activateRegularPolicy() {
        if NSApp.activationPolicy() != .regular {
            NSApp.setActivationPolicy(.regular)
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    private func syncActivationPolicyForOpenWindows() {
        let hasOpenRegularWindow = NSApp.windows.contains { window in
            (window.isVisible || window.isMiniaturized)
                && window.level == .normal
                && window.canBecomeMain
                && !(window is NSPanel)
        }
        if !hasOpenRegularWindow && NSApp.activationPolicy() != .accessory {
            NSApp.setActivationPolicy(.accessory)
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        // Reserved for M2 OAuth callback (`aurelix://auth/callback`)
        for url in urls where url.scheme?.lowercased() == "aurelix" {
            NotificationCenter.default.post(name: .aurelixDeepLinkReceived, object: url)
        }
    }

    private func installSignalHandlers() {
        for sig in [SIGTERM, SIGINT] {
            signal(sig, SIG_IGN)
            let source = Self.makeSignalSource(signal: sig)
            signalSources.append(source)
        }
    }

    private nonisolated static func makeSignalSource(signal sig: Int32) -> DispatchSourceSignal {
        let source = DispatchSource.makeSignalSource(signal: sig, queue: .global(qos: .userInitiated))
        source.setEventHandler {
            Self.cleanupSynchronouslyOnExit()
            exit(0)
        }
        source.resume()
        return source
    }

    private nonisolated static func cleanupSynchronouslyOnExit() {
        SystemProxyManager.restoreSynchronouslyIfNeeded(paths: .default)
        SystemProxyManager.restoreTunDNSSynchronouslyIfNeeded(paths: .default)
        PrivilegedHelperClient.stopMihomoSynchronously(socketPath: AppPaths.default.helperSocketPath)
        MihomoProcessManager.terminateOrphanSynchronously(paths: .default)
        ProxyWatchdogController.shared.disarm()
    }
}

extension Notification.Name {
    static let aurelixDeepLinkReceived = Notification.Name("link.aurelixes.macos.deepLink")
    static let aurelixOpenMainWindowRequested = Notification.Name("link.aurelixes.macos.openMainWindowRequested")
}
