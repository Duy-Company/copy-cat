import AppKit
import Sparkle

@MainActor
final class UpdateChecker {
    #if !DEBUG
    private lazy var controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
    #endif

    func start() {
        #if !DEBUG
        _ = controller
        #endif
    }

    func present() {
        NSApp.activate()
        #if DEBUG
        let alert = NSAlert()
        alert.messageText = "Updates are available in the release build"
        alert.informativeText = "Use the installed Copy Cat release to check for updates."
        alert.runModal()
        #else
        controller.checkForUpdates(nil)
        #endif
    }
}
