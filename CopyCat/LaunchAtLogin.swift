import Combine
import Foundation
import ServiceManagement

protocol LoginItemService {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
}

extension SMAppService: LoginItemService {}

@MainActor
final class LaunchAtLogin: ObservableObject {
    @Published private var status: SMAppService.Status = .notRegistered
    @Published private(set) var errorMessage: String?

    private let service: any LoginItemService
    private let defaults: UserDefaults
    private let configurationKey = "didConfigureLaunchAtLogin"

    var enabled: Bool { status == .enabled }
    var requiresApproval: Bool { status == .requiresApproval }

    init(service: any LoginItemService = SMAppService.mainApp, defaults: UserDefaults = .standard) {
        self.service = service
        self.defaults = defaults
    }

    func configureDefault() {
        refresh()
        guard !defaults.bool(forKey: configurationKey) else { return }
        setEnabled(true)
    }

    func refresh() {
        let updated = service.status
        guard status != updated else { return }
        status = updated
        errorMessage = nil
    }

    func setEnabled(_ shouldEnable: Bool) {
        refresh()
        let isRegistered = enabled || requiresApproval
        do {
            if shouldEnable && !isRegistered { try service.register() }
            if !shouldEnable && isRegistered { try service.unregister() }
        } catch {
            // Use the current system state even if Login Items changed during the request.
        }
        refresh()
        if shouldEnable == (enabled || requiresApproval) {
            defaults.set(true, forKey: configurationKey)
            errorMessage = nil
        } else {
            errorMessage = shouldEnable ? "macOS couldn’t enable Launch at Login." : "macOS couldn’t disable Launch at Login."
        }
    }

    func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
