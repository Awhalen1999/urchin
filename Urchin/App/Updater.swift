import Sparkle

/// Sparkle, which looks for a new version once a day. One it finds while you're in another app waits
/// in the ••• menu: Sparkle would open its window behind the others, and Urchin has no Dock icon to say so.
@Observable
final class Updater: NSObject, SPUStandardUserDriverDelegate {
    private(set) var newVersion: String?

    @ObservationIgnored private lazy var sparkle = SPUStandardUpdaterController(
        startingUpdater: false, updaterDelegate: nil, userDriverDelegate: self)

    func start() {
        sparkle.startUpdater()
    }

    /// Opens the update that's waiting, or looks for one.
    func check() {
        sparkle.checkForUpdates(nil)
    }

    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem, andInImmediateFocus isInFront: Bool) -> Bool {
        isInFront
    }

    func standardUserDriverWillHandleShowingUpdate(_ isShown: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        newVersion = isShown ? nil : update.displayVersionString
    }

    func standardUserDriverWillFinishUpdateSession() {
        newVersion = nil
    }
}
