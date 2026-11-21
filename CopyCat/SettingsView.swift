import AppKit
import SwiftUI
import Translation

enum Theme {
    static let ink = Color(red: 0.15, green: 0.12, blue: 0.09)
    static let muted = Color(red: 0.41, green: 0.38, blue: 0.34)
    static let orange = Color(red: 0.88, green: 0.32, blue: 0.04)
    static let gold = Color(red: 1, green: 0.75, blue: 0.24)
    static let cream = Color(red: 1, green: 0.96, blue: 0.87)
    static let border = Color(red: 0.92, green: 0.88, blue: 0.82)
    static let paper = Color(red: 0.985, green: 0.976, blue: 0.962)
}

struct ActionButtonStyle: ButtonStyle {
    var prominent = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 12)
            .frame(height: 33)
            .foregroundStyle(Theme.ink)
            .background(prominent ? Theme.gold : .white, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(prominent ? .clear : Theme.border))
            .opacity(enabled ? (configuration.isPressed ? 0.68 : 1) : 0.5)
    }
}

struct CatMark: View {
    let size: CGFloat

    var body: some View {
        Image("CatMark")
            .renderingMode(.original)
            .resizable().scaledToFit()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

@MainActor
final class SettingsModel: ObservableObject {
    @Published var shortcutFailed = false
    @Published var recordingAccessVisit: UUID?
    let record: (CaptureShortcut) -> Bool
    let adoptMacShortcut: () async -> Bool
    let recordingChanged: (Bool) -> Bool
    let capture: () -> Void
    let update: () -> Void
    let finish: () -> Void

    init(record: @escaping (CaptureShortcut) -> Bool, adoptMacShortcut: @escaping () async -> Bool,
         recordingChanged: @escaping (Bool) -> Bool,
         capture: @escaping () -> Void,
         update: @escaping () -> Void, finish: @escaping () -> Void) {
        self.record = record
        self.adoptMacShortcut = adoptMacShortcut
        self.recordingChanged = recordingChanged
        self.capture = capture
        self.update = update
        self.finish = finish
    }
}

struct SettingsView: View {
    @ObservedObject var preferences: Preferences
    @ObservedObject var model: SettingsModel
    @ObservedObject var recordingAccess: ScreenRecordingAccess
    @ObservedObject var launchAtLogin: LaunchAtLogin
    @State private var tab = "General"
    @State private var message: String?
    @State private var monitor: Any?
    @State private var setupStep = 1
    @State private var offeredOnboardingDownload = false
    @State private var adoptingMacShortcut = false
    private let tabs = ["General", "Frames", "Translation", "About"]

    var body: some View {
        VStack(spacing: 0) {
            heading
            Divider()
            if preferences.setupCompleted {
                navigation
                Divider()
                ScrollView {
                    Group {
                        switch tab {
                        case "Frames": frames
                        case "Translation": TranslationSettings(preferences: preferences)
                        case "About": about
                        default: general
                        }
                    }
                    .padding(.horizontal, 29)
                    .padding(.vertical, 22)
                }
                .defaultScrollAnchor(.top)
            } else {
                setup
            }
        }
        .frame(width: 570, height: 530)
        .background(.white)
        .foregroundStyle(Theme.ink)
        .preferredColorScheme(.light)
        .tint(Theme.orange)
        .onAppear {
            recordingAccess.refresh()
            launchAtLogin.refresh()
        }
        .onDisappear { stopRecording() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in recordingAccess.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            recordingAccess.refresh()
            launchAtLogin.refresh()
        }
        .onReceive(model.$recordingAccessVisit) { visit in
            guard visit != nil else { return }
            tab = "General"
            if !preferences.setupCompleted { setupStep = 1 }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in stopRecording() }

    }

    private var heading: some View {
        HStack(spacing: 14) {
            CatMark(size: 58).background(Theme.cream, in: RoundedRectangle(cornerRadius: 15))
            VStack(alignment: .leading, spacing: 4) {
                Text(preferences.setupCompleted ? "Copy Cat Settings" : "Welcome to Copy Cat")
                    .font(.system(size: 27, weight: .bold))
                Text(preferences.setupCompleted ? "Screenshot and translation preferences" : "Step \(setupStep) of 2 · \(setupStep == 1 ? "Capture shortcut" : "Translation languages")")
                    .font(.system(size: 12)).foregroundStyle(Theme.muted)
            }
            Spacer()
        }
        .padding(.top, 34).padding(.bottom, 20).padding(.horizontal, 29)
    }

    private var navigation: some View {
        HStack(spacing: 19) {
            ForEach(tabs, id: \.self) { item in
                Button {
                    stopRecording()
                    tab = item
                } label: {
                    VStack(spacing: 0) {
                        Text(item).font(.system(size: 12, weight: tab == item ? .semibold : .medium))
                            .foregroundStyle(tab == item ? Theme.ink : Theme.muted)
                            .frame(height: 41)
                        Capsule().fill(tab == item ? Theme.orange : .clear).frame(height: 2)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(tab == item ? .isSelected : [])
            }
            Spacer()
        }
        .padding(.horizontal, 29)
    }

    private var setup: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 17) {
                    if setupStep == 1 {
                        shortcutSection
                        permissionSection
                    } else {
                        TranslationSettings(preferences: preferences, onboardingDownloadOffered: $offeredOnboardingDownload)
                    }
                }
                .padding(.horizontal, 29).padding(.vertical, 20)
            }
            Divider()
            HStack {
                if setupStep == 2 {
                    Button("Back") { setupStep = 1 }.buttonStyle(ActionButtonStyle())
                }
                Spacer()
                Button(setupStep == 1 ? "Continue" : "Finish Setup") {
                    stopRecording()
                    if setupStep == 1 {
                        setupStep = 2
                    } else {
                        preferences.setupCompleted = true
                        model.finish()
                    }
                }
                .buttonStyle(ActionButtonStyle(prominent: true))
                .disabled(setupStep == 1 && (model.shortcutFailed || adoptingMacShortcut))
            }
            .padding(.horizontal, 29).padding(.vertical, 14)
        }
    }

    private var general: some View {
        VStack(alignment: .leading, spacing: 20) {
            permissionSection
            launchAtLoginSection
            shortcutSection
            settingsCard {
                Text("Save screenshots to").font(.system(size: 13, weight: .semibold))
                Text(preferences.saveFolder.path(percentEncoded: false))
                    .font(.caption).foregroundStyle(Theme.muted).textSelection(.enabled)
                HStack(spacing: 12) {
                    Button("Choose Folder…") { preferences.chooseSaveFolder() }.buttonStyle(ActionButtonStyle())
                    Button("Show in Finder") { NSWorkspace.shared.open(preferences.saveFolder) }.buttonStyle(.link)
                    if preferences.saveFolder != Preferences.documents {
                        Button("Use Documents") { preferences.setSaveFolder(Preferences.documents) }.buttonStyle(.link)
                    }
                }
            }
            settingsCard {
                Toggle("Show Copy Cat in the menu bar", isOn: $preferences.showMenuBar)
                    .toggleStyle(.switch)
                    .font(.system(size: 13, weight: .medium))
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("The capture shortcut stays available. Reopen Copy Cat to return to Settings.")
                    .font(.caption).foregroundStyle(Theme.muted)
            }
            Button("Capture Region", action: model.capture)
                .buttonStyle(ActionButtonStyle(prominent: true))
                .padding(.bottom, 2)
        }
    }

    private var launchAtLoginSection: some View {
        settingsCard {
            Toggle("Launch at Login", isOn: Binding(get: { launchAtLogin.enabled }, set: launchAtLogin.setEnabled))
                .toggleStyle(.switch)
                .font(.system(size: 13, weight: .medium))
            Text("Open Copy Cat automatically when you sign in to your Mac.")
                .font(.caption).foregroundStyle(Theme.muted)
            if let error = launchAtLogin.errorMessage {
                Text(error).font(.caption).foregroundStyle(Theme.orange)
            } else if launchAtLogin.requiresApproval {
                Text("Enable Copy Cat in Login Items to allow it to open automatically.")
                    .font(.caption).foregroundStyle(Theme.orange)
            }
            if launchAtLogin.requiresApproval || launchAtLogin.errorMessage != nil {
                Button("Open Login Items", action: launchAtLogin.openSystemSettings).buttonStyle(.link)
            }
        }
    }

    private var frames: some View {
        VStack(spacing: 16) {
            settingsCard {
                Picker("Screenshot frame", selection: $preferences.screenshotFrameStyle) {
                    ForEach(ScreenshotFrameStyle.allCases) { option in
                        Text(option.name).tag(option)
                    }
                }
                ScreenshotFrameExample(frame: preferences.screenshotFrame)
                    .frame(height: 145)
            }
            settingsCard {
                HStack {
                    Text("Padding").font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Text("\(preferences.screenshotFramePadding) pt")
                        .font(.caption.monospacedDigit()).foregroundStyle(Theme.muted)
                        .accessibilityHidden(true)
                }
                Slider(value: Binding(
                    get: { Double(preferences.screenshotFramePadding) },
                    set: { preferences.screenshotFramePadding = Int($0) }
                ), in: Double(ScreenshotFrame.paddingRange.lowerBound)...Double(ScreenshotFrame.paddingRange.upperBound), step: 1) {
                    Text("Padding")
                }
                .labelsHidden()
                .accessibilityValue("\(preferences.screenshotFramePadding) points")
                Divider().padding(.vertical, 4)
                Toggle("Drop shadow", isOn: $preferences.screenshotFrameShadow)
                    .toggleStyle(.switch)
                    .font(.system(size: 13, weight: .medium))
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var shortcutSection: some View {
        settingsCard {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Capture shortcut").font(.system(size: 13, weight: .semibold))
                    Text("Drag over an area to capture it.").font(.caption).foregroundStyle(Theme.muted)
                }
                Spacer()
                let shortcut = preferences.shortcut
                Text(!preferences.setupCompleted && shortcut == .standard ? "Cmd + Shift + D" : shortcut.display)
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    .background(Theme.cream, in: RoundedRectangle(cornerRadius: 6))
                Button(monitor == nil ? "Record Shortcut" : "Press Shortcut…", action: startRecording)
                    .buttonStyle(ActionButtonStyle())
            }
            if let message {
                Text(message).font(.caption).foregroundStyle(Theme.orange)
            } else if model.shortcutFailed {
                Text("This shortcut is unavailable. Record another shortcut to continue.")
                    .font(.caption).foregroundStyle(Theme.orange)
            }
            Divider().padding(.vertical, 2)
            Button("Replace macOS Screenshot (⇧⌘4)") {
                stopRecording()
                adoptingMacShortcut = true
                Task {
                    let adopted = await model.adoptMacShortcut()
                    adoptingMacShortcut = false
                    if adopted {
                        message = nil
                        model.shortcutFailed = false
                    } else {
                        message = "Turn off the selected-area shortcut under Screenshots, then click Replace again."
                        SystemSettings.keyboardShortcuts()
                    }
                }
            }
            .buttonStyle(ActionButtonStyle())
            .disabled(adoptingMacShortcut || preferences.shortcut == .macScreenshot)
            if preferences.shortcut == .macScreenshot {
                Text("⇧⌘4 is assigned to Copy Cat. Manage the macOS shortcut in System Settings.")
                    .font(.caption).foregroundStyle(Theme.muted)
            }
            Button("Open Keyboard Shortcuts", action: SystemSettings.keyboardShortcuts)
                .buttonStyle(.link)
        }
    }

    private var permissionSection: some View {
        settingsCard {
            HStack {
                Text("Screen Recording").font(.system(size: 13, weight: .semibold))
                Spacer()
                if recordingAccess.allowed {
                    Label("Allowed", systemImage: "checkmark.circle.fill")
                        .font(.caption).foregroundStyle(.green)
                } else {
                    Label("Access required", systemImage: "exclamationmark.circle")
                        .font(.caption).foregroundStyle(Theme.orange)
                }
            }
            if recordingAccess.allowed {
                Text("This copy of Copy Cat can capture your screen.")
                    .font(.caption).foregroundStyle(Theme.muted)
            } else {
                Text("Use Request Access, then allow Copy Cat in Screen & System Audio Recording if macOS asks.")
                    .font(.caption).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                Button("Request Access") { recordingAccess.request() }
                    .buttonStyle(ActionButtonStyle(prominent: true))
                    .disabled(recordingAccess.preparing)
                if recordingAccess.resetFailed {
                    Text("macOS couldn’t clear the old setting. Reopen the app from Applications to try again.")
                        .font(.caption).foregroundStyle(Theme.orange)
                }
            }
        }
    }

    private var about: some View {
        settingsCard {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Copy Cat").font(.system(size: 16, weight: .semibold))
                    Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0")")
                        .font(.caption).foregroundStyle(Theme.muted)
                }
                Spacer()
                Button("Check for Updates…", action: model.update)
                    .buttonStyle(ActionButtonStyle(prominent: true))
            }
        }
    }

    private func startRecording() {
        guard monitor == nil else { stopRecording(); return }
        _ = model.recordingChanged(true)
        message = "Press a key with ⌘, ⌥, or ⌃. Press Esc to cancel."
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 {
                stopRecording()
                return nil
            }
            guard !event.isARepeat else { return nil }
            guard let proposed = CaptureShortcut(event: event) else {
                message = "Use a key with ⌘, ⌥, or ⌃."
                return nil
            }
            if model.record(proposed) {
                stopRecording()
            } else {
                message = "\(proposed.display) is already in use. Try another shortcut."
            }
            return nil
        }
    }

    private func stopRecording() {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
        message = nil
        model.shortcutFailed = !model.recordingChanged(false)
    }
}


private func settingsCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
    VStack(alignment: .leading, spacing: 8, content: content)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(.white, in: RoundedRectangle(cornerRadius: 11))
        .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(Theme.border))
}

private struct TranslationSettings: View {
    struct Download: Identifiable {
        let id = UUID()
        let pair: TranslationPair
    }

    @ObservedObject var preferences: Preferences
    var onboardingDownloadOffered: Binding<Bool>?
    @State private var source: String?
    @State private var useSecondary = false
    @State private var download: Download?
    @State private var waiting: Download?
    @State private var status: LanguageAvailability.Status?
    @State private var message: String?

    private var sourceLanguage: String { source ?? preferences.secondary }
    private var targetLanguage: String { useSecondary ? preferences.secondary : preferences.primary }
    private var pair: TranslationPair {
        TranslationPair(source: Locale.Language(identifier: sourceLanguage), target: Locale.Language(identifier: targetLanguage))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            settingsCard {
                languagePicker("Primary language", selection: $preferences.primary)
                languagePicker("Secondary language", selection: $preferences.secondary)
                Text("Copy Cat uses the secondary language when the source matches the primary or that pair is unsupported.")
                    .font(.caption).foregroundStyle(Theme.muted)
            }
            settingsCard {
                Text("Offline language downloads").font(.system(size: 13, weight: .semibold))
                languagePicker("Source language", selection: Binding(get: { sourceLanguage }, set: { source = $0 }))
                if preferences.primary != preferences.secondary {
                    Picker("Download for", selection: $useSecondary) {
                        Text(Preferences.languageName(preferences.primary)).tag(false)
                        Text(Preferences.languageName(preferences.secondary)).tag(true)
                    }
                    .disabled(download != nil)
                }
                HStack {
                    if waiting != nil || download != nil {
                        ProgressView().controlSize(.small)
                    }
                    Text(message ?? statusText)
                        .font(.caption).foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 7)
                    Button(waiting == nil ? "Download…" : "Refresh") {
                        if waiting != nil {
                            Task { await refresh() }
                        } else {
                            requestDownload()
                        }
                    }
                    .buttonStyle(ActionButtonStyle(prominent: true))
                    .disabled(download != nil || status != .supported)
                }
            }
        }
        .task { await preferences.loadLanguages() }
        .task(id: pair) {
            status = nil
            message = nil
            waiting = nil
            let selected = pair
            let current = await selected.status
            guard !Task.isCancelled, selected == pair else { return }
            status = current
            if let onboardingDownloadOffered, !onboardingDownloadOffered.wrappedValue {
                onboardingDownloadOffered.wrappedValue = true
                if current == .supported { requestDownload() }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if download == nil { Task { await refresh() } }
        }
        .task(id: waiting?.id) {
            guard let waiting else { return }
            for _ in 0..<90 {
                await refresh()
                guard status == .supported, self.waiting?.id == waiting.id, !Task.isCancelled else { return }
                try? await Task.sleep(for: .seconds(2))
                if Task.isCancelled { return }
            }
            if self.waiting?.id == waiting.id {
                self.waiting = nil
                message = "Apple may still be downloading. Check again in Translation settings."
            }
        }
        .background {
            if let download {
                Color.clear.translationTask(source: download.pair.source, target: download.pair.target) { session in
                    do {
                        try await session.prepareTranslation()
                        guard !Task.isCancelled, self.download?.id == download.id else { return }
                        let current = await download.pair.status
                        guard !Task.isCancelled, self.download?.id == download.id else { return }
                        if self.pair == download.pair {
                            status = current
                            if current == .supported { waiting = download }
                        }
                    } catch {
                        guard !Task.isCancelled, self.download?.id == download.id else { return }
                        if self.pair == download.pair {
                            message = "Languages aren’t installed yet. Choose Download to try again."
                        }
                    }
                    self.download = nil
                }
                .id(download.id)
            }
        }
    }

    private var statusText: String {
        if download != nil { return "Follow the instructions in the Apple download window." }
        if waiting != nil { return "Waiting for Apple to install the language pair…" }
        switch status {
        case .installed: return "Installed and ready to translate."
        case .supported: return "Download this language pair to use it in the screenshot editor."
        case .unsupported: return "Choose a different source or destination language."
        case nil: return "Checking language availability…"
        @unknown default: return "Language status is unavailable."
        }
    }

    private func requestDownload() {
        guard status == .supported, download == nil else { return }
        message = nil
        waiting = nil
        download = Download(pair: pair)
    }

    private func refresh() async {
        let selected = pair
        let current = await selected.status
        guard !Task.isCancelled, selected == pair else { return }
        status = current
        if current != .supported { waiting = nil; message = nil }
    }

    private func languagePicker(_ title: String, selection: Binding<String>) -> some View {
        let ids = Set(preferences.languages + [preferences.primary, preferences.secondary, selection.wrappedValue])
        return HStack {
            Text(title)
            Spacer()
            Picker(title, selection: selection) {
                ForEach(ids.sorted { Preferences.languageName($0) < Preferences.languageName($1) }, id: \.self) { id in
                    Text(Preferences.languageName(id)).tag(id)
                }
            }
            .labelsHidden()
            .frame(width: 175)
            .disabled(download != nil)
        }
    }
}
