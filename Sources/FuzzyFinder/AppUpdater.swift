import AppKit
import Foundation
import Observation
import Sparkle

/// Coordinates Sparkle 2 auto-updates with clean activation under `.accessory` background mode.
@MainActor
@Observable
public final class AppUpdater {
    public private(set) var canCheckForUpdates = false
    public var automaticallyChecksForUpdates: Bool {
        didSet {
            guard automaticallyChecksForUpdates != oldValue else { return }
            controller?.updater.automaticallyChecksForUpdates = automaticallyChecksForUpdates
        }
    }

    private let controller: SPUStandardUpdaterController?
    private var canCheckObservation: NSKeyValueObservation?

    public init() {
        let env = ProcessInfo.processInfo.environment
        let isBundle = Bundle.main.bundleURL.pathExtension == "app"
        let disabledByEnv = env["FUZZYFINDER_DISABLE_UPDATER"] == "1"

        guard isBundle && !disabledByEnv else {
            self.controller = nil
            self.automaticallyChecksForUpdates = true
            return
        }

        let updaterController = SPUStandardUpdaterController(
            startingUpdater: true,
            updaterDelegate: nil,
            userDriverDelegate: nil
        )
        self.controller = updaterController
        self.automaticallyChecksForUpdates = updaterController.updater.automaticallyChecksForUpdates
        self.canCheckForUpdates = updaterController.updater.canCheckForUpdates

        self.canCheckObservation = updaterController.updater.observe(
            \.canCheckForUpdates,
            options: [.initial, .new]
        ) { [weak self] _, change in
            let canCheck = change.newValue
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.canCheckForUpdates = canCheck ?? self.controller?.updater.canCheckForUpdates ?? false
            }
        }
    }

    public func checkForUpdates() {
        guard let controller else { return }
        NSApp.activate(ignoringOtherApps: true)
        controller.checkForUpdates(nil)
    }
}
