import AppKit
import Combine
import Security

@MainActor
final class ScreenRecordingAccess: ObservableObject {
    @Published private(set) var allowed = false
    @Published private(set) var preparing = true
    @Published private(set) var resetFailed = false
    private var requested = false

    private static let signingRequirementKey = "screenRecordingSigningRequirement"

    @discardableResult
    func refresh() -> Bool {
        let current = CGPreflightScreenCaptureAccess()
        if allowed != current { allowed = current }
        return current
    }

    // Returns whether to bring the permission section forward after an installed update.
    func prepareForInstalledBuild(previousSetup: Bool) async -> Bool {
        defer { preparing = false }
        let hasAccess = refresh()
        guard let identifier = Bundle.main.bundleIdentifier,
              Self.isInstalled(Bundle.main.bundleURL),
              let requirement = Self.signingRequirement(for: Bundle.main.bundleURL) else {
            return false
        }

        let defaults = UserDefaults.standard
        let previousRequirement = defaults.string(forKey: Self.signingRequirementKey)
        guard previousRequirement != requirement else { return false }

        // A valid grant may remain applicable across versions signed by the same developer.
        if hasAccess || (previousRequirement == nil && !previousSetup) {
            defaults.set(requirement, forKey: Self.signingRequirementKey)
            return false
        }

        let reset = await Task.detached(priority: .userInitiated) { Self.resetScreenCapture(for: identifier) }.value
        resetFailed = !reset
        if reset {
            defaults.set(requirement, forKey: Self.signingRequirementKey)
        }
        return !refresh()
    }

    func request() {
        guard !preparing, !refresh() else { return }
        if requested {
            SystemSettings.screenRecording()
            return
        }
        requested = true
        _ = CGRequestScreenCaptureAccess()
        refresh()
    }

    private static func isInstalled(_ bundleURL: URL) -> Bool {
        let path = bundleURL.resolvingSymlinksInPath().path
        return FileManager.default.urls(for: .applicationDirectory, in: [.localDomainMask, .userDomainMask])
            .contains { path.hasPrefix($0.resolvingSymlinksInPath().path + "/") }
    }

    private static func signingRequirement(for bundleURL: URL) -> String? {
        let flags = SecCSFlags(rawValue: 0)
        var code: SecStaticCode?
        var requirement: SecRequirement?
        var description: CFString?
        guard SecStaticCodeCreateWithPath(bundleURL as CFURL, flags, &code) == errSecSuccess, let code,
              SecCodeCopyDesignatedRequirement(code, flags, &requirement) == errSecSuccess, let requirement,
              SecRequirementCopyString(requirement, flags, &description) == errSecSuccess,
              let description else { return nil }
        return description as String
    }

    private nonisolated static func resetScreenCapture(for identifier: String) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        process.arguments = ["reset", "ScreenCapture", identifier]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationReason == .exit && process.terminationStatus == 0
        } catch {
            return false
        }
    }
}
