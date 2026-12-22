import Combine
import Foundation
#if canImport(Sparkle)
import Sparkle
#endif

/// Observable wrapper around Sparkle 2's `SPUStandardUpdaterController` for SwiftUI.
@MainActor
final class SparkleUpdaterController: ObservableObject {
    @Published private(set) var canCheckForUpdates = false
    @Published var automaticallyChecksForUpdates = true {
        didSet {
            #if canImport(Sparkle)
            updaterController?.updater.automaticallyChecksForUpdates = automaticallyChecksForUpdates
            #endif
        }
    }
    @Published private(set) var statusMessage: String?

    #if canImport(Sparkle)
    private var updaterController: SPUStandardUpdaterController?
    private let userDriverDelegate = SparkleUserDriverDelegate()
    private var canCheckCancellable: AnyCancellable?
    #endif

    init(startingUpdater: Bool = true) {
        #if canImport(Sparkle)
        let publicKey = (Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let feedURL = (Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        guard !publicKey.isEmpty, !feedURL.isEmpty else {
            self.canCheckForUpdates = false
            self.automaticallyChecksForUpdates = false
            self.statusMessage = "Automatic updates are disabled in local development builds (SUPublicEDKey not configured)."
            return
        }

        let controller = SPUStandardUpdaterController(
            startingUpdater: startingUpdater,
            updaterDelegate: nil,
            userDriverDelegate: userDriverDelegate
        )
        self.updaterController = controller
        self.automaticallyChecksForUpdates = controller.updater.automaticallyChecksForUpdates
        self.canCheckCancellable = controller.updater.publisher(for: \.canCheckForUpdates)
            .receive(on: RunLoop.main)
            .sink { [weak self] canCheck in
                self?.canCheckForUpdates = canCheck
            }
        #else
        self.canCheckForUpdates = false
        self.statusMessage = "Sparkle framework not linked in this build."
        #endif
    }

    func checkForUpdates() {
        #if canImport(Sparkle)
        statusMessage = nil
        updaterController?.checkForUpdates(nil)
        #else
        statusMessage = "Sparkle framework is not linked in this build."
        #endif
    }
}

#if canImport(Sparkle)
private final class SparkleUserDriverDelegate: NSObject, SPUStandardUserDriverDelegate {
    @objc(standardUserDriverShouldShowVersionHistoryForAppcastItem:)
    func standardUserDriverShouldShowVersionHistory(for item: SUAppcastItem) -> Bool {
        false
    }
}
#endif
