import AppKit
import Carbon
import SwiftUI
import Translation

struct CaptureShortcut: Equatable {
    static let standard = Self(key: UInt32(kVK_ANSI_D), modifiers: UInt32(cmdKey | shiftKey), label: "D")
    static let macScreenshot = Self(key: UInt32(kVK_ANSI_4), modifiers: UInt32(cmdKey | shiftKey), label: "4")
    let key: UInt32
    let modifiers: UInt32
    let label: String

    var display: String {
        let symbols = [(controlKey, "⌃"), (optionKey, "⌥"), (shiftKey, "⇧"), (cmdKey, "⌘")]
        return symbols.compactMap { (modifiers & UInt32($0.0)) != 0 ? $0.1 : nil }.joined() + label
    }

    func usesSameKeys(as other: Self) -> Bool { key == other.key && modifiers == other.modifiers }

    init(key: UInt32, modifiers: UInt32, label: String) {
        self.key = key
        self.modifiers = modifiers
        self.label = label
    }

    init?(event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard flags.contains(.command) || flags.contains(.option) || flags.contains(.control) else { return nil }
        let mapping: [(NSEvent.ModifierFlags, Int)] = [
            (.command, cmdKey), (.shift, shiftKey), (.option, optionKey), (.control, controlKey)
        ]
        let special: [UInt16: String] = [
            36: "↵", 48: "⇥", 49: "Space", 51: "⌫", 117: "⌦",
            123: "←", 124: "→", 125: "↓", 126: "↑", 115: "Home", 119: "End", 116: "Page Up", 121: "Page Down",
            122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6",
            98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12"
        ]
        let typed = event.characters(byApplyingModifiers: []) ?? ""
        guard let label = special[event.keyCode] ?? (typed.unicodeScalars.allSatisfy {
            !CharacterSet.controlCharacters.contains($0) && $0.properties.generalCategory != .privateUse
        } && !typed.isEmpty ? typed.uppercased() : nil) else { return nil }
        self.init(key: UInt32(event.keyCode), modifiers: mapping.reduce(0) {
            flags.contains($1.0) ? $0 | UInt32($1.1) : $0
        }, label: label)
    }
}

@MainActor
final class Preferences: ObservableObject {
    private let defaults = UserDefaults.standard
    @Published private(set) var shortcut: CaptureShortcut
    @Published var showMenuBar: Bool { didSet { defaults.set(showMenuBar, forKey: "showMenuBar") } }
    @Published var primary: String { didSet { defaults.set(primary, forKey: "primaryLanguage") } }
    @Published var secondary: String { didSet { defaults.set(secondary, forKey: "secondaryLanguage") } }
    @Published private(set) var saveFolder: URL
    @Published private(set) var languages: [String] = []
    @Published var setupCompleted: Bool { didSet { defaults.set(setupCompleted, forKey: "setupCompleted") } }
    @Published var screenshotFrameStyle: ScreenshotFrameStyle {
        didSet { defaults.set(screenshotFrameStyle.rawValue, forKey: "screenshotFrameStyle") }
    }
    @Published var screenshotFramePadding: Int {
        didSet { defaults.set(screenshotFramePadding, forKey: "screenshotFramePadding") }
    }
    @Published var screenshotFrameShadow: Bool {
        didSet { defaults.set(screenshotFrameShadow, forKey: "screenshotFrameShadow") }
    }

    var screenshotFrame: ScreenshotFrame {
        ScreenshotFrame(style: screenshotFrameStyle, padding: screenshotFramePadding, shadow: screenshotFrameShadow)
    }

    init() {
        defaults.register(defaults: [
            "showMenuBar": true, "primaryLanguage": "vi", "secondaryLanguage": "en", "setupCompleted": false,
            "screenshotFramePadding": ScreenshotFrame.defaultPadding, "screenshotFrameShadow": true
        ])
        if let label = defaults.string(forKey: "shortcutLabel") {
            shortcut = CaptureShortcut(
                key: UInt32(defaults.integer(forKey: "shortcutKey")),
                modifiers: UInt32(defaults.integer(forKey: "shortcutModifiers")),
                label: label
            )
        } else {
            shortcut = .standard
        }
        showMenuBar = defaults.bool(forKey: "showMenuBar")
        primary = defaults.string(forKey: "primaryLanguage") ?? "vi"
        secondary = defaults.string(forKey: "secondaryLanguage") ?? "en"
        saveFolder = defaults.string(forKey: "saveFolder").map { URL(fileURLWithPath: $0, isDirectory: true) } ?? Self.documents
        setupCompleted = defaults.bool(forKey: "setupCompleted")
        screenshotFrameStyle = defaults.string(forKey: "screenshotFrameStyle").flatMap(ScreenshotFrameStyle.init(rawValue:)) ?? .none
        screenshotFramePadding = min(max(defaults.integer(forKey: "screenshotFramePadding"), ScreenshotFrame.paddingRange.lowerBound),
                                     ScreenshotFrame.paddingRange.upperBound)
        screenshotFrameShadow = defaults.bool(forKey: "screenshotFrameShadow")
    }

    func store(_ value: CaptureShortcut) {
        shortcut = value
        defaults.set(Int(value.key), forKey: "shortcutKey")
        defaults.set(Int(value.modifiers), forKey: "shortcutModifiers")
        defaults.set(value.label, forKey: "shortcutLabel")
    }

    static var documents: URL { URL.documentsDirectory }

    func chooseSaveFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Choose"
        panel.message = "Choose where Copy Cat saves screenshots."
        panel.directoryURL = saveFolder
        let complete: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            if response == .OK, let folder = panel.url { self?.setSaveFolder(folder) }
        }
        if let window = NSApp.keyWindow { panel.beginSheetModal(for: window, completionHandler: complete) }
        else { complete(panel.runModal()) }
    }

    func setSaveFolder(_ folder: URL) {
        saveFolder = folder
        if folder == Self.documents { defaults.removeObject(forKey: "saveFolder") }
        else { defaults.set(folder.path, forKey: "saveFolder") }
    }

    func loadLanguages() async {
        guard languages.isEmpty else { return }
        let supported = await LanguageAvailability().supportedLanguages
        languages = Array(Set(supported.map { $0.minimalIdentifier }))
            .sorted { Self.languageName($0).localizedCompare(Self.languageName($1)) == .orderedAscending }
    }

    static func languageName(_ id: String) -> String {
        Locale(identifier: "en").localizedString(forIdentifier: id.replacingOccurrences(of: "-", with: "_")) ?? id
    }
}

@MainActor
final class GlobalShortcut {
    private var handler: EventHandlerRef?
    private var registration: EventHotKeyRef?
    private var current: CaptureShortcut?
    private var nextID: UInt32 = 0
    private var activeID: UInt32 = 0
    private let signature: OSType = 0x43504354
    var action: (() -> Void)?

    init() {
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, ref in
            guard let event, let ref else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            let result = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                           nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard result == noErr else { return result }
            return MainActor.assumeIsolated {
                let controller = Unmanaged<GlobalShortcut>.fromOpaque(ref).takeUnretainedValue()
                guard id.signature == controller.signature, id.id == controller.activeID else {
                    return OSStatus(eventNotHandledErr)
                }
                controller.action?()
                return noErr
            }
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    func register(_ shortcut: CaptureShortcut) -> Bool {
        guard handler != nil else { return false }
        if current?.usesSameKeys(as: shortcut) == true { return true }
        nextID &+= 1
        var proposed: EventHotKeyRef?
        let id = EventHotKeyID(signature: signature, id: nextID)
        let status = RegisterEventHotKey(shortcut.key, shortcut.modifiers, id, GetApplicationEventTarget(), 0, &proposed)
        guard status == noErr, let proposed else { return false }
        if let registration { UnregisterEventHotKey(registration) }
        registration = proposed
        activeID = id.id
        current = shortcut
        return true
    }

    func suspend() {
        if let registration { UnregisterEventHotKey(registration) }
        registration = nil
        current = nil
        activeID = 0
    }

    func shutdown() {
        suspend()
        if let handler { RemoveEventHandler(handler) }
        handler = nil
    }
}

enum SystemSettings {
    static func keyboardShortcuts() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension?Shortcuts")!)
    }

    static func screenRecording() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
    }
}
