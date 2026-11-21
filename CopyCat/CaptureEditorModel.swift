import AppKit
import ImageIO
import SwiftUI
import Translation
import UniformTypeIdentifiers

struct TranslationPair: Equatable {
    let source: Locale.Language
    let target: Locale.Language

    var status: LanguageAvailability.Status {
        get async {
            guard source.maximalIdentifier != target.maximalIdentifier else { return .unsupported }
            return await LanguageAvailability().status(from: source, to: target)
        }
    }
}

struct SelectionTranslation: Identifiable {
    let id = UUID()
    let pair: TranslationPair
    let text: String
}

@MainActor
final class CaptureEditorModel: ObservableObject {
    let image: CGImage
    let captureScale: CGFloat
    private let preferences: Preferences
    let undoManager = UndoManager()
    @Published private(set) var analysis: CaptureAnalysis?
    @Published private(set) var marks: [Mark] = []
    @Published private(set) var blurPatches: [UUID: BlurPatch] = [:]
    @Published var selectedAnnotation: UUID?
    @Published var title = defaultTitle
    static let defaultTitle = "Screenshot"
    @Published private(set) var feedback: String?
    @Published private(set) var saveFeedback = false
    @Published private(set) var saving = false
    @Published var tool: EditorTool = .select
    @Published var selection: OCRSelection?
    @Published var selectingText = false
    @Published var translationPresented = false
    @Published private(set) var legacyTranslation: SelectionTranslation?
    @Published private(set) var translationText: String?
    @Published private(set) var translationError: String?
    @Published private(set) var translating = false
    private var analysisTask: Task<Void, Never>?
    private var renderTask: Task<Void, Never>?
    private var copyTask: Task<Void, Never>?
    private var translationTask: Task<Void, Never>?
    private var feedbackTask: Task<Void, Never>?
    private var closed = false
    private var revision = UUID()
    private var savedTitle: String?
    private var savedRevision: UUID?
    private var savedFrame: ScreenshotFrame?

    struct BlurPatch: Sendable {
        let rect: CGRect
        let image: CGImage
    }

    var needsSaveConfirmation: Bool {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return !name.isEmpty && name != Self.defaultTitle
            && (savedTitle != name || savedRevision != revision || savedFrame != preferences.screenshotFrame)
    }

    var imageSize: CGSize { CGSize(width: image.width, height: image.height) }

    init(image: CGImage, captureScale: CGFloat, preferences: Preferences) {
        self.image = image
        self.captureScale = captureScale
        self.preferences = preferences
        undoManager.groupsByEvent = false
    }

    var frameLayout: ScreenshotFrame.Layout {
        preferences.screenshotFrame.layout(for: imageSize, scale: captureScale)
    }

    var pixelLabel: String {
        let size = frameLayout.size
        return "\(Int(size.width)) × \(Int(size.height)) px"
    }

    var displayTitle: String {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? Self.defaultTitle : name
    }
    var nextStep: Int { (marks.last(where: { $0.tool == .step })?.step ?? 0) + 1 }
    var visibleLines: [OCRLine] { (analysis?.lines ?? []).filter { !isConcealed($0.bounds) } }
    var visibleCodes: [DetectedCode] { (analysis?.codes ?? []).filter { !isConcealed($0.bounds) } }

    func startAnalysis() {
        let image = image
        analysisTask = Task(priority: .userInitiated) { [weak self] in
            let result = await Task.detached(priority: .userInitiated) { CaptureAnalysis.run(on: image) }.value
            guard !Task.isCancelled else { return }
            self?.analysis = result
        }
    }

    func close() {
        closed = true
        undoManager.removeAllActions()
        analysisTask?.cancel()
        renderTask?.cancel()
        copyTask?.cancel()
        feedbackTask?.cancel()
        clearTranslation()
    }

    func append(_ mark: Mark) {
        var item = mark
        item.sourceFrame = Markup.intrinsicBounds(for: item, size: imageSize)
        edit(marks + [item], selection: item.id)
        tool = .arrange
    }

    func moveAnnotation(_ id: UUID, to frame: CGRect) {
        guard let index = marks.firstIndex(where: { $0.id == id }),
              marks[index].arrangedBounds(in: imageSize) != frame else { return }
        var updated = marks
        updated[index].frame = frame
        edit(updated, selection: id)
    }

    private func edit(_ replacement: [Mark], selection nextSelection: UUID?, revision nextRevision: UUID = UUID()) {
        let previous = marks
        let previousRevision = revision
        let previousSelection = selectedAnnotation
        let needsGroup = !undoManager.isUndoing && !undoManager.isRedoing
        if needsGroup { undoManager.beginUndoGrouping() }
        undoManager.registerUndo(withTarget: self) {
            $0.edit(previous, selection: previousSelection, revision: previousRevision)
        }
        undoManager.setActionName("Annotation")
        if needsGroup { undoManager.endUndoGrouping() }
        marks = replacement
        selectedAnnotation = nextSelection
        revision = nextRevision
        selection = nil
        clearTranslation()
        updateBlurPatches()
    }

    private func isConcealed(_ rect: CGRect) -> Bool {
        marks.contains { $0.concealsText && $0.arrangedBounds(in: imageSize).intersects(rect) }
    }

    private func updateBlurPatches() {
        let image = image
        let size = imageSize
        let regions = marks.filter(\.concealsText).map {
            (id: $0.id, rect: $0.arrangedBounds(in: size).pixels(in: size).integral.intersection(CGRect(origin: .zero, size: size)))
        }.filter { !$0.rect.isEmpty }
        let unchanged = blurPatches.filter { key, patch in regions.contains { $0.id == key && $0.rect == patch.rect } }
        let needed = regions.filter { unchanged[$0.id] == nil }
        blurPatches = unchanged
        renderTask?.cancel()
        guard !needed.isEmpty else { return }
        renderTask = Task(priority: .userInitiated) { [weak self] in
            let generated = await Task.detached(priority: .userInitiated) {
                needed.compactMap { entry -> (UUID, BlurPatch)? in
                    guard let patch = Markup.blurredPatch(image, rect: entry.rect) else { return nil }
                    return (entry.id, BlurPatch(rect: entry.rect, image: patch))
                }
            }.value
            guard !Task.isCancelled, let self else { return }
            for (id, patch) in generated { self.blurPatches[id] = patch }
        }
    }

    func clearTranslation() {
        translationTask?.cancel()
        translationTask = nil
        legacyTranslation = nil
        translationText = nil
        translationError = nil
        translating = false
        translationPresented = false
    }

    func translate(primary: String, secondary: String) {
        guard let selection else { return }
        clearTranslation()
        translationPresented = true
        translating = true
        let text = selection.text.trimmingCharacters(in: .whitespacesAndNewlines)
        translationTask = Task { [weak self] in
            guard let self else { return }
            guard let source = CaptureAnalysis.sourceLanguage(in: text) else {
                self.completeTranslation(error: "The source language couldn’t be identified.")
                return
            }
            let primaryPair = TranslationPair(source: source, target: Locale.Language(identifier: primary))
            let secondaryPair = TranslationPair(source: source, target: Locale.Language(identifier: secondary))
            for pair in primaryPair == secondaryPair ? [primaryPair] : [primaryPair, secondaryPair] {
                let status = await pair.status
                guard !Task.isCancelled else { return }
                if status == .unsupported { continue }
                guard status == .installed else {
                    self.completeTranslation(error: "Install \(Preferences.languageName(source.minimalIdentifier)) and \(Preferences.languageName(pair.target.minimalIdentifier)) in Copy Cat Settings → Translation.")
                    return
                }
                if #available(macOS 26, *) {
                    let session = TranslationSession(installedSource: pair.source, target: pair.target)
                    do {
                        let response = try await session.translate(text)
                        if !Task.isCancelled { self.completeTranslation(text: response.targetText) }
                    } catch {
                        if !Task.isCancelled { self.completeTranslation(error: "Translation is unavailable. Check your languages in Settings.") }
                    }
                } else {
                    self.legacyTranslation = SelectionTranslation(pair: pair, text: text)
                }
                return
            }
            self.completeTranslation(error: "Apple Translation doesn’t support this language pair.")
        }
    }

    func runLegacyTranslation(_ job: SelectionTranslation, session: TranslationSession) async {
        guard legacyTranslation?.id == job.id else { return }
        let availability = await job.pair.status
        guard !Task.isCancelled, legacyTranslation?.id == job.id else { return }
        guard availability == .installed else {
            completeTranslation(error: "Install this language pair in Settings → Translation.")
            return
        }
        do {
            let result = try await session.translate(job.text)
            if !Task.isCancelled, legacyTranslation?.id == job.id { completeTranslation(text: result.targetText) }
        } catch {
            if !Task.isCancelled, legacyTranslation?.id == job.id { completeTranslation(error: "Translation is unavailable. Check your languages in Settings.") }
        }
    }

    private func completeTranslation(text: String? = nil, error: String? = nil) {
        translationText = text
        translationError = error
        translating = false
        legacyTranslation = nil
    }

    func copyText(_ text: String, feedback: String = "Text copied") {
        copyTask?.cancel()
        let board = NSPasteboard.general
        board.clearContents()
        if board.setString(text, forType: .string) { showFeedback(feedback) }
        else { showFeedback("Couldn’t copy text.") }
    }

    func copyImage(to board: NSPasteboard = .general) {
        copyTask?.cancel()
        let image = image
        let marks = marks
        let frame = frameLayout
        let title = displayTitle
        copyTask = Task { [weak self] in
            let data = await Task.detached(priority: .userInitiated) {
                Self.render(image, marks: marks, frame: frame, title: title).flatMap(Self.png)
            }.value
            guard let self, !self.closed, !Task.isCancelled else { return }
            guard let data else {
                self.showFeedback("Couldn’t export the image.")
                return
            }
            let item = NSPasteboardItem()
            guard item.setData(data, forType: .png) else {
                self.showFeedback("Couldn’t copy the image.")
                return
            }
            board.clearContents()
            self.showFeedback(board.writeObjects([item]) ? "Image copied" : "Couldn’t copy the image.")
        }
    }

    @discardableResult
    func saveImage(to folder: URL) async -> Bool {
        guard !saving, !closed else { return false }
        saving = true
        let image = image
        let marks = marks
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let frame = frameLayout
        let frameTitle = displayTitle
        let revision = revision
        let saved = await Task.detached(priority: .userInitiated) {
            guard let data = Self.render(image, marks: marks, frame: frame, title: frameTitle).flatMap(Self.png) else { return false }
            return (try? Self.writePNG(data, to: folder, title: name)) != nil
        }.value
        saving = false
        guard !closed else { return saved }
        if saved {
            savedTitle = name
            savedRevision = revision
            savedFrame = frame.frame
            let folderName = folder == .documentsDirectory ? "Documents" : FileManager.default.displayName(atPath: folder.path)
            showFeedback("Saved to \(folderName)", saved: true)
        } else {
            showFeedback("Couldn’t save here. Check the folder in Settings.")
        }
        return saved
    }

    nonisolated static func writePNG(_ data: Data, to folder: URL, title: String = "") throws -> URL {
        let unwanted = CharacterSet(charactersIn: "/\\:").union(.controlCharacters).union(.newlines)
        var base = title.components(separatedBy: unwanted).joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        if base.lowercased().hasSuffix(".png") { base.removeLast(4) }
        if base.isEmpty || title == "Screenshot" {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
            base = "Copy Cat \(formatter.string(from: Date()))"
        }
        base = String(base.prefix(55))
        if folder == .documentsDirectory {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        for occurrence in 1...1000 {
            let suffix = occurrence == 1 ? "" : " \(occurrence)"
            let file = folder.appendingPathComponent("\(base)\(suffix).png", isDirectory: false)
            do {
                try data.write(to: file, options: .withoutOverwriting)
                return file
            } catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileWriteFileExistsError {
                continue
            }
        }
        throw CocoaError(.fileWriteFileExists)
    }

    func pin(_ show: @escaping (CGImage) -> Void) {
        let image = image
        let marks = marks
        let frame = frameLayout
        let title = displayTitle
        Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                Self.render(image, marks: marks, frame: frame, title: title)
            }.value
            guard let self, !self.closed else { return }
            if let result { show(result); self.showFeedback("Screenshot pinned") }
            else { self.showFeedback("Couldn’t pin the image.") }
        }
    }

    private nonisolated static func render(_ image: CGImage, marks: [Mark], frame: ScreenshotFrame.Layout,
                                           title: String) -> CGImage? {
        Markup.render(image, marks: marks).flatMap { frame.render($0, title: title) }
    }

    private nonisolated static func png(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let output = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(output, image, nil)
        return CGImageDestinationFinalize(output) ? data as Data : nil
    }

    private func showFeedback(_ value: String, saved: Bool = false) {
        feedbackTask?.cancel()
        withAnimation(.easeOut(duration: 0.2)) {
            saveFeedback = saved
            feedback = value
        }
        feedbackTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.6))
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.15)) {
                self?.feedback = nil
                self?.saveFeedback = false
            }
        }
    }
}
