import AppKit
import Combine
import SwiftUI

@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private let preferences = Preferences()
    private let shortcut = GlobalShortcut()
    private let picker = RegionPicker()
    private let updates = UpdateChecker()
    private let recordingAccess = ScreenRecordingAccess()
    private let launchAtLogin = LaunchAtLogin()
    private var settingsModel: SettingsModel?
    private var settings: NSWindow?
    private var status: NSStatusItem?
    private var editor: NSWindowController?
    private var pins: [UUID: NSWindowController] = [:]
    private var subscriptions: Set<AnyCancellable> = []
    private var capturing = false
    private let windows = WindowObserver()

    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.appearance = NSAppearance(named: .aqua)
        launchAtLogin.configureDefault()
        updates.start()
        shortcut.action = { [weak self] in self?.beginCapture() }
        let registered = shortcut.register(preferences.shortcut)
        preferences.$showMenuBar.sink { [weak self] enabled in self?.configureStatusItem(enabled) }.store(in: &subscriptions)
        preferences.$shortcut.sink { [weak self] value in self?.makeMenus(for: value) }.store(in: &subscriptions)
        Task { [weak self] in
            guard let self else { return }
            let needsAccess = await self.recordingAccess.prepareForInstalledBuild(previousSetup: self.preferences.setupCompleted)
            if needsAccess {
                self.openCapturePermissionSettings()
            } else if !self.preferences.setupCompleted || !registered {
                self.openSettings()
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if let window = editor?.window, window.isVisible {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate()
        } else {
            openSettings()
        }
        return false
    }

    func applicationDidResignActive(_ notification: Notification) {
        if let window = editor?.window as? CaptureWindow, window.isVisible {
            window.requestCloseOnFocusLoss()
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let window = editor?.window as? CaptureWindow, window.needsSaveConfirmation else { return .terminateNow }
        guard window.canConfirmDismissal else { return .terminateCancel }
        window.confirmDismissal { approved in
            sender.reply(toApplicationShouldTerminate: approved)
        }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        picker.finish(nil)
        shortcut.shutdown()
    }

    @objc private func beginCapture() {
        guard !capturing else { return }
        if picker.isRunning { picker.finish(nil); return }
        guard recordingAccess.refresh() else {
            openCapturePermissionSettings()
            return
        }
        if let window = editor?.window as? CaptureWindow, window.needsSaveConfirmation {
            window.confirmDismissal { [weak self, weak window] approved in
                guard approved else { return }
                window?.closeAfterConfirmation()
                self?.beginCapture()
            }
            return
        }
        let previousWindow = editor?.window as? CaptureWindow
        let restorePreviousWindow = previousWindow?.isVisible == true && previousWindow?.isMiniaturized == false
        previousWindow?.orderOut(nil)
        settings?.orderOut(nil)
        picker.begin { [weak self, weak previousWindow] rectangle in
            guard let self else { return }
            guard let rectangle else {
                if restorePreviousWindow { self.restoreEditor(previousWindow) }
                return
            }
            self.capturing = true
            Task {
                defer { self.capturing = false }
                do {
                    // Let WindowServer commit the hidden picker windows before the one-shot capture.
                    try await Task.sleep(for: .milliseconds(50))
                    let screenshot = try await ScreenCapture.take(rectangle)
                    previousWindow?.close()
                    self.openEditor(screenshot)
                } catch {
                    if !self.recordingAccess.refresh() {
                        self.openCapturePermissionSettings()
                        return
                    }
                    NSApp.activate()
                    let alert = NSAlert()
                    alert.messageText = "Couldn’t capture the selected area"
                    alert.informativeText = "Make sure Copy Cat has screen recording permission and the selected display is still connected. Then try again."
                    alert.runModal()
                    if restorePreviousWindow { self.restoreEditor(previousWindow) }
                }
            }
        }
    }

    private func restoreEditor(_ window: CaptureWindow?) {
        guard let window, !window.isClosed, editor?.window === window else { return }
        window.makeKeyAndOrderFront(nil)
    }

    private func openCapturePermissionSettings() {
        openSettings()
        settingsModel?.recordingAccessVisit = UUID()
    }

    @objc private func openSettings() {
        if settings == nil {
            let model = SettingsModel(
                record: { [weak self] value in self?.setShortcut(value) ?? false },
                adoptMacShortcut: { [weak self] in
                    guard let self else { return false }
                    return await SystemScreenshotShortcut.replace { self.setShortcut(.macScreenshot) }
                },
                recordingChanged: { [weak self] in self?.changeShortcutRecording($0) ?? false },
                capture: { [weak self] in self?.beginCapture() },
                update: { [weak self] in self?.checkForUpdates() },
                finish: { [weak self] in self?.settings?.orderOut(nil) }
            )
            model.shortcutFailed = !shortcut.register(preferences.shortcut)
            settingsModel = model
            let view = SettingsView(preferences: preferences, model: model, recordingAccess: recordingAccess,
                                    launchAtLogin: launchAtLogin)
            let controller = NSHostingController(rootView: view)
            let window = NSWindow(contentViewController: controller)
            window.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
            window.title = "Copy Cat Settings"
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.backgroundColor = .white
            window.isReleasedWhenClosed = false
            window.setContentSize(NSSize(width: 570, height: 530))
            window.center()
            settings = window
        }
        NSApp.activate()
        settings?.makeKeyAndOrderFront(nil)
    }

    private func changeShortcutRecording(_ recording: Bool) -> Bool {
        if recording {
            shortcut.suspend()
            return true
        }
        return shortcut.register(preferences.shortcut)
    }

    private func setShortcut(_ value: CaptureShortcut) -> Bool {
        guard shortcut.register(value) else { return false }
        preferences.store(value)
        return true
    }

    @objc private func checkForUpdates() {
        updates.present()
    }

    private var activeUndoManager: UndoManager? {
        if let field = NSApp.keyWindow?.firstResponder as? NSTextView, field.isEditable {
            return field.undoManager
        }
        return NSApp.keyWindow?.undoManager
    }

    @objc private func undoEdit() { activeUndoManager?.undo() }
    @objc private func redoEdit() { activeUndoManager?.redo() }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(undoEdit): return activeUndoManager?.canUndo == true
        case #selector(redoEdit): return activeUndoManager?.canRedo == true
        default: return true
        }
    }

    private func configureStatusItem(_ enabled: Bool) {
        if enabled {
            if status == nil {
                let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
                let image = NSImage(named: "CatMark")?.copy() as? NSImage
                image?.size = NSSize(width: 18, height: 18)
                image?.isTemplate = true
                item.button?.image = image ?? NSImage(systemSymbolName: "viewfinder", accessibilityDescription: "Copy Cat")
                item.button?.setAccessibilityLabel("Copy Cat")
                status = item
            }
            makeMenus(for: preferences.shortcut)
        } else if let status {
            NSStatusBar.system.removeStatusItem(status)
            self.status = nil
        }
    }

    private func makeMenus(for value: CaptureShortcut) {
        let main = NSMenu()
        let app = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(menuItem("Settings…", #selector(openSettings), key: ","))
        appMenu.addItem(menuItem("Check for Updates…", #selector(checkForUpdates)))
        appMenu.addItem(.separator())
        appMenu.addItem(menuItem("Quit Copy Cat", #selector(NSApplication.terminate(_:)), key: "q", target: NSApp))
        app.submenu = appMenu
        main.addItem(app)
        let edit = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(menuItem("Undo", #selector(undoEdit), key: "z"))
        let redo = menuItem("Redo", #selector(redoEdit), key: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redo)
        editMenu.addItem(.separator())
        for (title, selector, key) in [
            ("Copy", #selector(NSText.copy(_:)), "c"), ("Select All", #selector(NSText.selectAll(_:)), "a")
        ] {
            editMenu.addItem(NSMenuItem(title: title, action: selector, keyEquivalent: key))
        }
        edit.submenu = editMenu
        main.addItem(edit)
        let window = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(NSMenuItem(title: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))
        window.submenu = windowMenu
        main.addItem(window)
        NSApp.mainMenu = main
        NSApp.windowsMenu = windowMenu

        let menu = NSMenu()
        let capture = menuItem("Capture Region", #selector(beginCapture))
        if value.label.count == 1 {
            capture.keyEquivalent = value.label.lowercased()
            let mapping: [(UInt32, NSEvent.ModifierFlags)] = [(256, .command), (512, .shift), (2048, .option), (4096, .control)]
            capture.keyEquivalentModifierMask = mapping.reduce(into: []) { flags, pair in
                if value.modifiers & pair.0 != 0 { flags.insert(pair.1) }
            }
        } else {
            capture.title += "   \(value.display)"
        }
        menu.addItem(capture)
        menu.addItem(.separator())
        menu.addItem(menuItem("Settings…", #selector(openSettings), key: ","))
        menu.addItem(menuItem("Check for Updates…", #selector(checkForUpdates)))
        menu.addItem(.separator())
        menu.addItem(menuItem("Quit Copy Cat", #selector(NSApplication.terminate(_:)), key: "q", target: NSApp))
        status?.menu = menu
    }

    private func menuItem(_ title: String, _ action: Selector, key: String = "", target: AnyObject? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = target ?? self
        return item
    }

    private func openEditor(_ screenshot: CapturedScreen) {
        let image = screenshot.image
        let model = CaptureEditorModel(image: image, captureScale: screenshot.scale, preferences: preferences)
        let view = CaptureEditor(model: model, preferences: preferences,
                                 openSettings: { [weak self] in self?.openSettings() },
                                 pin: { [weak self] image in self?.openPin(image) })
        let window = CaptureWindow(contentViewController: NSHostingController(rootView: view))
        window.model = model
        window.saveFolder = { [weak self] in self?.preferences.saveFolder ?? .documentsDirectory }
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.title = "Copy Cat — Screenshot"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.backgroundColor = .white
        window.minSize = NSSize(width: 630, height: 264)
        let area = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }?.visibleFrame
            ?? NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1152, height: 720)
        let outputSize = model.frameLayout.size
        let width = max(630, outputSize.width / screenshot.scale + 40)
        let height = max(264, outputSize.height / screenshot.scale + 156)
        let size = CGSize(width: min(width, area.width * 0.94), height: min(height, area.height * 0.90))
        window.setFrame(CGRect(x: area.midX - size.width / 2, y: area.midY - size.height / 2, width: size.width, height: size.height), display: false)
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        let controller = NSWindowController(window: window)
        editor = controller
        window.delegate = windows
        window.onClose = { [weak self, weak window] in
            guard let self, self.editor?.window === window else { return }
            self.editor = nil
        }
        NSApp.activate()
        controller.showWindow(nil)
        window.makeKeyAndOrderFront(nil)
        model.startAnalysis()
    }

    private func openPin(_ image: CGImage) {
        let id = UUID()
        let panel = PinPanel(contentRect: NSRect(x: 0, y: 0, width: 350, height: 250),
                             styleMask: [.titled, .closable, .resizable, .utilityWindow],
                             backing: .buffered, defer: false)
        panel.title = "Pinned Screenshot"
        panel.backgroundColor = .white
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.minSize = NSSize(width: 170, height: 110)
        panel.isReleasedWhenClosed = false
        panel.contentViewController = NSHostingController(rootView: PinView(image: image) { [weak panel] opacity in
            panel?.alphaValue = opacity
        })
        let area = (NSApp.keyWindow?.screen ?? NSScreen.main)?.visibleFrame ?? CGRect(x: 0, y: 0, width: 900, height: 550)
        let scale = min(450 / CGFloat(image.width), 350 / CGFloat(image.height))
        let size = CGSize(width: max(225, CGFloat(image.width) * scale), height: max(130, CGFloat(image.height) * scale + 68))
        panel.setFrame(CGRect(x: area.maxX - size.width - 25, y: area.maxY - size.height - 28, width: size.width, height: size.height), display: false)
        let controller = NSWindowController(window: panel)
        pins[id] = controller
        windows.observe(panel) { [weak self] in self?.pins[id] = nil }
        controller.showWindow(nil)
    }
}

@MainActor
private final class WindowObserver: NSObject, NSWindowDelegate {
    private var actions: [ObjectIdentifier: () -> Void] = [:]

    func observe(_ window: NSWindow, close: @escaping () -> Void) {
        actions[ObjectIdentifier(window)] = close
        window.delegate = self
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        actions.removeValue(forKey: ObjectIdentifier(window))?()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard let window = sender as? CaptureWindow, window.needsSaveConfirmation else { return true }
        window.close()
        return false
    }

    func windowDidResignKey(_ notification: Notification) {
        guard let window = notification.object as? CaptureWindow else { return }
        Task { @MainActor [weak window] in
            guard let window, window.isVisible, !window.isKeyWindow,
                  !(NSApp.keyWindow is NSPanel) else { return }
            window.requestCloseOnFocusLoss()
        }
    }
}

private final class CaptureWindow: NSWindow {
    weak var model: CaptureEditorModel?
    var saveFolder: () -> URL = { .documentsDirectory }
    var onClose: (() -> Void)?
    private(set) var isClosed = false
    private var confirming = false

    override var undoManager: UndoManager? { model?.undoManager }
    var needsSaveConfirmation: Bool { model?.needsSaveConfirmation == true }
    var canConfirmDismissal: Bool { attachedSheet == nil && !confirming }

    override func miniaturize(_ sender: Any?) { close() }
    override func performMiniaturize(_ sender: Any?) { close() }
    override func performClose(_ sender: Any?) { close() }

    override func close() {
        guard needsSaveConfirmation else { closeAfterConfirmation(); return }
        confirmDismissal { [weak self] approved in
            if approved { self?.closeAfterConfirmation() }
        }
    }

    func closeAfterConfirmation() {
        guard !isClosed else { return }
        isClosed = true
        model?.close()
        model = nil
        contentViewController = nil
        contentView = nil
        let completion = onClose
        onClose = nil
        super.close()
        completion?()
    }

    func requestCloseOnFocusLoss() {
        guard needsSaveConfirmation, canConfirmDismissal, model?.saving != true else { return }
        close()
    }

    func confirmDismissal(_ completion: @escaping (Bool) -> Void) {
        guard !confirming else { completion(false); return }
        guard let model, model.needsSaveConfirmation else { completion(true); return }
        guard attachedSheet == nil else { completion(false); return }
        confirming = true
        let alert = NSAlert()
        alert.messageText = "Save this screenshot?"
        alert.informativeText = "Save “\(model.title)” before closing this window."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Discard")
        alert.addButton(withTitle: "Keep Editing")
        alert.buttons[1].hasDestructiveAction = true
        alert.buttons[2].keyEquivalent = "\u{1b}"
        alert.beginSheetModal(for: self) { [weak self, weak model] response in
            guard let self else { completion(false); return }
            if response == .alertFirstButtonReturn, let model {
                Task {
                    let saved = await model.saveImage(to: self.saveFolder())
                    self.confirming = false
                    completion(saved && !model.needsSaveConfirmation)
                }
            } else {
                self.confirming = false
                completion(response == .alertSecondButtonReturn)
            }
        }
    }
}

private final class PinPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

private struct PinView: View {
    let image: CGImage
    let onOpacity: (Double) -> Void
    @State private var opacity = 1.0

    var body: some View {
        VStack(spacing: 0) {
            Image(decorative: image, scale: 1)
                .resizable().aspectRatio(contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: .infinity).padding(8)
                .accessibilityLabel("Pinned screenshot")
            Divider()
            HStack {
                Image(systemName: "circle.lefthalf.filled").foregroundStyle(Theme.muted).accessibilityHidden(true)
                Slider(value: $opacity, in: 0.3...1) { Text("Pin opacity") }
                    .labelsHidden().onChange(of: opacity) { _, value in onOpacity(value) }
                Text("\(Int(opacity * 100))%").monospacedDigit().frame(width: 43, alignment: .trailing)
            }
            .font(.caption).padding(.horizontal, 12).padding(.vertical, 6)
        }
        .background(.white).tint(Theme.orange).preferredColorScheme(.light)
    }
}
