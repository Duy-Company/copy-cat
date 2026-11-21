import Carbon
import Foundation

enum SystemScreenshotShortcut {
    private static let domain = "com.apple.symbolichotkeys" as CFString
    private static let key = "AppleSymbolicHotKeys" as CFString
    private static let regionSlot = "30"
    private static let settingsHelper = "/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings"

    @MainActor
    static func replace(register: () -> Bool) async -> Bool {
        let shortcuts = read()
        let existing = shortcuts[regionSlot] as? [String: Any]
        if let existing {
            if let enabled = existing["enabled"] as? Bool, !enabled { return register() }
            if let value = existing["value"] as? [String: Any],
               let parameters = value["parameters"] as? [Int], parameters.count >= 3,
               (parameters[1] != kVK_ANSI_4 || parameters[2] != 1_179_648) {
                return register()
            }
        }
        guard FileManager.default.isExecutableFile(atPath: settingsHelper) else { return false }
        var replacement = existing ?? [
            "value": ["type": "standard", "parameters": [52, kVK_ANSI_4, 1_179_648]]
        ]
        replacement["enabled"] = false
        var modified = shortcuts
        modified[regionSlot] = replacement
        let applied = store(modified)
        if applied, await reload(), register() { return true }

        var restored = read()
        restored[regionSlot] = existing
        if store(restored) { _ = await reload() }
        return false
    }

    private static func read() -> [String: Any] {
        CFPreferencesCopyValue(key, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String: Any] ?? [:]
    }

    private static func store(_ shortcuts: [String: Any]) -> Bool {
        CFPreferencesSetValue(key, shortcuts as CFDictionary, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        return CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
    }

    private static func reload() async -> Bool {
        await Task.detached {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: settingsHelper)
            process.arguments = ["-u"]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            do {
                try process.run()
                process.waitUntilExit()
                return process.terminationStatus == 0
            } catch {
                return false
            }
        }.value
    }
}
