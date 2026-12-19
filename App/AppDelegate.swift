import AppKit
import AurelixShared
import Foundation
import MihomoCore
import SystemProxyCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var signalSources: [DispatchSourceSignal] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        installSignalHandlers()
    }

    func applicationWillTerminate(_ notification: Notification) {
        Self.cleanupSynchronouslyOnExit()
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
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .global(qos: .userInitiated))
            source.setEventHandler {
                Self.cleanupSynchronouslyOnExit()
                exit(0)
            }
            source.resume()
            signalSources.append(source)
        }
    }

    private nonisolated static func cleanupSynchronouslyOnExit() {
        SystemProxyManager.restoreSynchronouslyIfNeeded(paths: .default)
        MihomoProcessManager.terminateOrphanSynchronously(paths: .default)
    }
}

extension Notification.Name {
    static let aurelixDeepLinkReceived = Notification.Name("link.aurelixes.macos.deepLink")
}
