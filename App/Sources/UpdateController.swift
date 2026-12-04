import Foundation
import AppKit
import Sparkle

/// Wraps Sparkle 2 for in-app updates.
///
/// Behaviour (configured in `project.yml` → Info.plist):
/// - checks the GitHub Releases appcast once a day,
/// - downloads new versions silently in the background,
/// - installs on quit, or immediately when the user taps "Restart to Update".
///
/// Right before any install the open `.chiffres` package is snapshotted and its lock released
/// (see `beforeInstall`, wired up by `AppState`).
@MainActor
@Observable
final class UpdateController: NSObject, SPUUpdaterDelegate {
    /// Display version of an update that is downloaded and waiting to be installed.
    private(set) var stagedVersion: String?
    private(set) var canCheckForUpdates = false
    private(set) var lastCheckDate: Date?
    private(set) var automaticallyChecks = true
    private(set) var automaticallyDownloads = true

    /// Called just before Sparkle installs an update (snapshot + release package lock).
    @ObservationIgnored var beforeInstall: (() -> Void)?

    @ObservationIgnored private var controller: SPUStandardUpdaterController!
    @ObservationIgnored private var immediateInstall: (() -> Void)?
    @ObservationIgnored private var observations: [NSKeyValueObservation] = []

    override init() {
        super.init()
        controller = SPUStandardUpdaterController(
            startingUpdater: true,
            updaterDelegate: self,
            userDriverDelegate: nil
        )
        let updater = controller.updater
        observations = [
            updater.observe(\.canCheckForUpdates, options: [.initial, .new]) { [weak self] u, _ in
                MainActor.assumeIsolated { self?.canCheckForUpdates = u.canCheckForUpdates }
            },
            updater.observe(\.automaticallyChecksForUpdates, options: [.initial, .new]) { [weak self] u, _ in
                MainActor.assumeIsolated { self?.automaticallyChecks = u.automaticallyChecksForUpdates }
            },
            updater.observe(\.automaticallyDownloadsUpdates, options: [.initial, .new]) { [weak self] u, _ in
                MainActor.assumeIsolated { self?.automaticallyDownloads = u.automaticallyDownloadsUpdates }
            }
        ]
        lastCheckDate = updater.lastUpdateCheckDate
    }

    var currentVersionString: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "\(short) (\(build))"
    }

    // MARK: - Actions

    func checkForUpdates() {
        controller.checkForUpdates(nil)
    }

    func setAutomaticallyChecks(_ value: Bool) {
        controller.updater.automaticallyChecksForUpdates = value
    }

    func setAutomaticallyDownloads(_ value: Bool) {
        controller.updater.automaticallyDownloadsUpdates = value
    }

    /// Installs the staged update right now and relaunches.
    func restartToUpdate() {
        if let immediateInstall {
            immediateInstall()
        } else {
            checkForUpdates()
        }
    }

    // MARK: - SPUUpdaterDelegate

    func updater(_ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem, immediateInstallationBlock immediateInstallHandler: @escaping () -> Void) -> Bool {
        stagedVersion = item.displayVersionString
        immediateInstall = immediateInstallHandler
        // We take control so the sidebar pill can trigger an immediate install.
        // Sparkle still installs on quit regardless.
        return true
    }

    func updater(_ updater: SPUUpdater, willInstallUpdate item: SUAppcastItem) {
        beforeInstall?()
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: Error?) {
        lastCheckDate = updater.lastUpdateCheckDate
    }
}
