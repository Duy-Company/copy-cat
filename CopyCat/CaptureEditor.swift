import AppKit
import SwiftUI
import Translation

struct CaptureEditor: View {
    @ObservedObject var model: CaptureEditorModel
    @ObservedObject var preferences: Preferences
    let openSettings: () -> Void
    let pin: (CGImage) -> Void
    @State private var style = AnnotationStyle()
    @State private var color = Color(cgColor: Markup.orange)
    @State private var showTextStyle = false
    @State private var editingTitle = false
    @FocusState private var titleFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            toolbar
            Divider()
            ScreenshotCanvas(model: model, preferences: preferences, style: style)
        }
        .frame(minWidth: 630, minHeight: 245)
        .foregroundStyle(Theme.ink)
        .background(.white)
        .preferredColorScheme(.light)
        .tint(Theme.orange)
        .overlay(alignment: .topTrailing) {
            if let feedback = model.feedback {
                Label(feedback, systemImage: model.saveFeedback ? "checkmark.circle.fill" : "info.circle")
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 12).padding(.vertical, 9)
                    .background(.white, in: RoundedRectangle(cornerRadius: 9))
                    .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(Theme.border) }
                    .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
                    .padding(.top, 82).padding(.trailing, 16)
                    .transition(.offset(y: -8).combined(with: .opacity))
                    .allowsHitTesting(false)
                    .accessibilityAddTraits(.updatesFrequently)
            }
        }
        .onChange(of: color) { _, value in
            if let cgColor = NSColor(value).usingColorSpace(.sRGB)?.cgColor { style.color = cgColor }
        }
        .onChange(of: model.tool) {
            model.selection = nil
            model.selectingText = false
            model.clearTranslation()
        }
        .background {
            if let job = model.legacyTranslation {
                Color.clear
                    .translationTask(source: job.pair.source, target: job.pair.target) { session in
                        await model.runLegacyTranslation(job, session: session)
                    }
                    .id(job.id)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 9) {
            CatMark(size: 34).background(Theme.cream, in: RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 2) {
                if editingTitle {
                    TextField("Screenshot", text: $model.title)
                        .textFieldStyle(.plain)
                        .font(.system(size: 17, weight: .bold))
                        .focused($titleFocused)
                        .onSubmit(completeTitleEdit)
                        .onChange(of: titleFocused) { _, focused in
                            if !focused { completeTitleEdit() }
                        }
                        .accessibilityLabel("Screenshot name")
                } else {
                    Button {
                        editingTitle = true
                        titleFocused = true
                    } label: {
                        Text(model.title.isEmpty ? CaptureEditorModel.defaultTitle : model.title)
                            .font(.system(size: 17, weight: .bold)).lineLimit(1)
                    }
                    .buttonStyle(.plain)
                    .help("Click to rename this screenshot")
                    .accessibilityLabel("Rename screenshot: \(model.title)")
                }
                Text(model.pixelLabel).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 12)
            HStack(spacing: 4) {
                ScreenshotFramePicker(preferences: preferences)
                    .padding(.trailing, 4)
                iconAction("Pin", symbol: "pin") { model.pin(pin) }
                iconAction("Save", symbol: model.saveFeedback ? "checkmark" : "arrow.down.to.line") {
                    Task { await model.saveImage(to: preferences.saveFolder) }
                }
                .disabled(model.saving)
                iconAction("Copy Image", symbol: "square.on.square", prominent: true) { model.copyImage() }
            }
            .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.top, 3).padding(.horizontal, 15).padding(.bottom, 7)
    }

    private func completeTitleEdit() {
        model.title = model.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if model.title.isEmpty { model.title = CaptureEditorModel.defaultTitle }
        editingTitle = false
    }

    private var toolbar: some View {
        HStack(spacing: 4) {
            ForEach(EditorTool.allCases) { tool in
                Button {
                    model.selectedAnnotation = nil
                    model.tool = tool
                    showTextStyle = false
                } label: {
                    Image(systemName: tool.icon)
                        .font(.system(size: 14, weight: .medium))
                        .frame(width: 30, height: 28)
                        .background(model.tool == tool ? Theme.cream : .clear, in: RoundedRectangle(cornerRadius: 6))
                        .foregroundStyle(model.tool == tool ? Theme.orange : Theme.ink)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tool.rawValue)
                .accessibilityAddTraits(model.tool == tool ? .isSelected : [])
                .help(tool.rawValue)
            }
            Divider().frame(height: 17).padding(.horizontal, 4)
            toolbarButton("Undo", icon: "arrow.uturn.backward") { model.undoManager.undo() }
                .disabled(!model.undoManager.canUndo)
            toolbarButton("Redo", icon: "arrow.uturn.forward") { model.undoManager.redo() }
                .disabled(!model.undoManager.canRedo)
            Spacer(minLength: 8)
            if model.tool == .text {
                toolbarButton("Text Style", icon: "textformat.size") { showTextStyle.toggle() }
                    .popover(isPresented: $showTextStyle) { textStyle }
            }
            if [.pencil, .line, .arrow, .rectangle, .step].contains(model.tool) {
                Menu {
                    ForEach([2, 3, 5, 8], id: \.self) { width in
                        Button("\(width) pt") { style.strokeWidth = CGFloat(width) }
                    }
                } label: {
                    Image(systemName: "lineweight").accessibilityLabel("Stroke width")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Stroke width")
            }
            ColorPicker("Annotation color", selection: $color, supportsOpacity: false)
                .labelsHidden().controlSize(.small).help("Annotation color")
            toolbarButton("Settings", icon: "gearshape", action: openSettings)
        }
        .padding(.horizontal, 11).padding(.vertical, 5)
    }

    private func iconAction(_ title: String, symbol: String, prominent: Bool = false,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .contentTransition(.symbolEffect(.replace))
                .animation(.easeOut(duration: 0.2), value: symbol)
        }
        .buttonStyle(ActionButtonStyle(prominent: prominent))
        .help(title)
        .accessibilityLabel(title)
    }

    private var textStyle: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Text Style").font(.headline)
            Picker("Font", selection: $style.font) {
                ForEach(AnnotationFont.allCases) { Text($0.rawValue).tag($0) }
            }
            Stepper("Size  \(Int(style.fontSize)) pt", value: $style.fontSize, in: 8...96, step: 1)
            HStack {
                Toggle("Bold", isOn: $style.bold)
                Toggle("Italic", isOn: $style.italic)
            }
        }
        .padding(13).frame(width: 220)
        .background(.white)
    }

    private func toolbarButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).frame(width: 29, height: 28) }
            .buttonStyle(.borderless).help(title).accessibilityLabel(title)
    }
}

private struct ScreenshotCanvas: View {
    @ObservedObject var model: CaptureEditorModel
    @ObservedObject var preferences: Preferences
    let style: AnnotationStyle
    @Environment(\.displayScale) private var displayScale
    @State private var draft: Mark?
    @State private var arrangement: AnnotationArrangement?
    @State private var arrangedFrame: CGRect?
    @State private var textLocation: CGPoint?
    @State private var enteringText = false
    @State private var annotationText = ""
    @State private var activeBarcode: Int?

    var body: some View {
        GeometryReader { geometry in
            let pixels = model.imageSize
            let layout = model.frameLayout
            let framed = layout.frame.style != .none
            let title = model.displayTitle
            let zoom = min(1 / displayScale, max(1, geometry.size.width - 32) / layout.size.width,
                           max(1, geometry.size.height - 32) / layout.size.height)
            let size = CGSize(width: pixels.width * zoom, height: pixels.height * zoom)
            let origin = CGPoint(
                x: ((geometry.size.width - layout.size.width * zoom) / 2 * displayScale).rounded() / displayScale,
                y: ((geometry.size.height - layout.size.height * zoom) / 2 * displayScale).rounded() / displayScale
            )
            let x = origin.x + layout.imageRect.minX * zoom
            let y = origin.y + layout.imageRect.minY * zoom
            ZStack(alignment: .topLeading) {
                Color.white.onTapGesture {
                    model.selectedAnnotation = nil
                    updateSelection(nil)
                }
                if framed {
                    Canvas { context, _ in
                        context.withCGContext { cg in
                            cg.scaleBy(x: zoom, y: zoom)
                            layout.drawDecoration(in: cg, title: title)
                        }
                    }
                    .frame(width: layout.size.width * zoom, height: layout.size.height * zoom)
                    .offset(x: origin.x, y: origin.y)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    imageLayer(size: size, pixels: pixels, zoom: zoom, layout: layout).offset(x: x, y: y)
                } else {
                    imageLayer(size: size, pixels: pixels, zoom: zoom, layout: layout)
                        .background(.white)
                        .overlay { Rectangle().strokeBorder(Theme.border.opacity(0.7), lineWidth: 0.5).allowsHitTesting(false) }
                        .shadow(color: .black.opacity(0.13), radius: 8, y: 3)
                        .offset(x: x, y: y)
                }
                if model.tool == .select, !model.selectingText, let selection = model.selection,
                   !selection.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    let location = selection.anchor.onImage(size)
                    translationButton
                        .position(x: min(max(18, x + location.maxX + 14), geometry.size.width - 18),
                                  y: min(max(17, y + location.maxY + 16), geometry.size.height - 17))
                }
            }
        }
        .onChange(of: model.tool) {
            draft = nil
            arrangement = nil
            arrangedFrame = nil
            activeBarcode = nil
        }
        .alert("Add Text", isPresented: $enteringText) {
            TextField("Annotation", text: $annotationText)
            Button("Cancel", role: .cancel) { textLocation = nil }
            Button("Add") { addText() }
        }
    }

    private func imageLayer(size: CGSize, pixels: CGSize, zoom: CGFloat, layout: ScreenshotFrame.Layout) -> some View {
        ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                Image(decorative: model.image, scale: 1)
                    .resizable()
                    .interpolation(abs(zoom * displayScale - 1) < 0.001 ? .none : .high)
                    .frame(width: size.width, height: size.height)
                    .accessibilityLabel("Captured screenshot")
                renderedAnnotations(size: size, pixels: pixels)
            }
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: layout.imageTopRadius * zoom,
                                              bottomLeadingRadius: layout.radius * zoom,
                                              bottomTrailingRadius: layout.radius * zoom,
                                              topTrailingRadius: layout.imageTopRadius * zoom,
                                              style: .circular))
            if let selected = model.selectedAnnotation, let mark = model.marks.first(where: { $0.id == selected }) {
                let box = displayedFrame(mark, pixels: pixels).onImage(size)
                Rectangle().strokeBorder(Theme.orange, lineWidth: 1).at(box)
                ForEach(AnnotationArrangement.Corner.allCases, id: \.self) { corner in
                    Circle().fill(.white).overlay { Circle().strokeBorder(Theme.orange, lineWidth: 1.3) }
                        .frame(width: 7, height: 7)
                        .position(corner.location(in: box))
                }
            }
            if model.tool == .select {
                if let selection = model.selection {
                    ForEach(Array(selection.rects.enumerated()), id: \.offset) { _, rect in
                        Color.accentColor.opacity(0.27).at(rect.onImage(size)).allowsHitTesting(false)
                    }
                }
                OCRSelectionSurface(
                    lines: model.visibleLines, selection: model.selection, update: updateSelection,
                    copy: { model.copyText($0) },
                    beginAnnotation: { point in
                        beginArrangement(at: point, size: size, pixels: pixels)
                        return arrangement != nil
                    },
                    dragAnnotation: { translation, dragging in
                        updateArrangement(by: translation, size: size, dragging: dragging)
                    }
                )
                .frame(width: size.width, height: size.height)
                barcodeLayers(size: size)
            } else {
                drawingLayer(size: size, pixels: pixels)
            }
        }
        .frame(width: size.width, height: size.height)
    }

    private func updateSelection(_ selection: OCRSelection?, dragging: Bool = false) {
        if model.selectingText != dragging { model.selectingText = dragging }
        guard selection != model.selection else { return }
        model.clearTranslation()
        model.selection = selection
    }

    private var translationButton: some View {
        Button {
            model.translate(primary: preferences.primary, secondary: preferences.secondary)
        } label: {
            Image(systemName: "translate").font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .frame(width: 29, height: 28)
                .background(Theme.gold, in: RoundedRectangle(cornerRadius: 7))
                .shadow(color: .black.opacity(0.16), radius: 4, y: 2)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Translate selection")
        .help("Translate selection")
        .popover(isPresented: $model.translationPresented) {
            VStack(alignment: .leading, spacing: 8) {
                if model.translating {
                    HStack(spacing: 7) {
                        ProgressView().controlSize(.small)
                        Text("Translating…").font(.system(size: 13))
                    }
                } else if let result = model.translationText {
                    TranslationPopoverText(text: result)
                } else if let message = model.translationError {
                    TranslationPopoverText(text: message)
                }
            }
            .padding(13)
            .foregroundStyle(Theme.ink)
            .background(.white)
        }
    }

    @ViewBuilder private func barcodeLayers(size: CGSize) -> some View {
        ForEach(model.visibleCodes) { code in
            let frame = code.bounds.onImage(size).insetBy(dx: -2, dy: -2)
            Button {
                updateSelection(nil)
                activeBarcode = code.id
            } label: {
                RoundedRectangle(cornerRadius: 5)
                    .strokeBorder(Theme.gold, style: StrokeStyle(lineWidth: 2, dash: [5, 3]))
                    .background(Theme.gold.opacity(0.12), in: RoundedRectangle(cornerRadius: 5))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(code.payload)
            .accessibilityLabel("Show \(code.format)")
            .popover(isPresented: Binding(get: { activeBarcode == code.id }, set: { if !$0 { activeBarcode = nil } })) {
                VStack(alignment: .leading, spacing: 8) {
                    Label(code.format, systemImage: code.format == "QR code" ? "qrcode" : "barcode")
                        .font(.system(size: 12, weight: .semibold))
                    Text(code.payload).textSelection(.enabled).font(.system(size: 12)).lineLimit(6)
                    HStack {
                        Button("Copy") { model.copyText(code.payload, feedback: "Code value copied") }
                        if let link = code.link { Button("Open Link") { NSWorkspace.shared.open(link) } }
                    }.buttonStyle(.link)
                }
                .padding(13).frame(width: 240, alignment: .leading)
            }
            .at(frame)
        }
    }

    private func displayedFrame(_ mark: Mark, pixels: CGSize) -> CGRect {
        if arrangement?.id == mark.id, let arrangedFrame { return arrangedFrame }
        return mark.arrangedBounds(in: pixels)
    }

    private func renderedAnnotations(size: CGSize, pixels: CGSize) -> some View {
        Canvas { context, _ in
            context.withCGContext { cg in
                cg.translateBy(x: 0, y: size.height)
                cg.scaleBy(x: size.width / pixels.width, y: -size.height / pixels.height)
                for mark in model.marks where mark.concealsText {
                    let frame = displayedFrame(mark, pixels: pixels)
                    if let patch = model.blurPatches[mark.id], frame == mark.arrangedBounds(in: pixels) {
                        cg.draw(patch.image, in: patch.rect)
                    } else {
                        drawPendingBlur(frame.pixels(in: pixels), in: cg)
                    }
                }
                for var mark in model.marks where !mark.concealsText {
                    if arrangement?.id == mark.id, let arrangedFrame { mark.frame = arrangedFrame }
                    Markup.drawShape(mark, in: cg, size: pixels)
                }
                if let draft {
                    if draft.concealsText { drawPendingBlur(draft.bounds.pixels(in: pixels), in: cg) }
                    else { Markup.drawShape(draft, in: cg, size: pixels) }
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(false)
    }

    private func drawPendingBlur(_ frame: CGRect, in context: CGContext) {
        context.setFillColor(CGColor(srgbRed: 0.94, green: 0.84, blue: 0.65, alpha: 0.96))
        context.fill(frame)
    }

    private func beginArrangement(at point: CGPoint, size: CGSize, pixels: CGSize) {
        let hit = AnnotationArrangement.hit(at: point, marks: model.marks, selected: model.selectedAnnotation,
                                            size: size, pixels: pixels)
        // Drawing tools can start a new stroke on top of an unselected mark.
        arrangement = model.tool == .select || hit?.id == model.selectedAnnotation ? hit : nil
        model.selectedAnnotation = arrangement?.id
    }

    private func updateArrangement(by translation: CGSize, size: CGSize, dragging: Bool) {
        guard let arrangement else { return }
        let frame = arrangement.transformed(by: translation, viewSize: size)
        if dragging {
            arrangedFrame = frame
        } else {
            model.moveAnnotation(arrangement.id, to: frame)
            self.arrangement = nil
            arrangedFrame = nil
        }
    }

    private func drawingLayer(size: CGSize, pixels: CGSize) -> some View {
        Rectangle().fill(.clear)
            .frame(width: size.width, height: size.height)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { value in
                    if draft == nil, arrangement == nil, model.selectedAnnotation != nil {
                        beginArrangement(at: value.startLocation, size: size, pixels: pixels)
                    }
                    if arrangement != nil {
                        updateArrangement(by: value.translation, size: size, dragging: true)
                        return
                    }
                    guard model.tool != .text else { return }
                    if draft == nil {
                        let start = normalized(value.startLocation, size: size)
                        draft = Mark(tool: model.tool, start: start, end: start, step: model.nextStep,
                                     points: model.tool == .pencil ? [start] : [], style: style, pixelScale: model.captureScale)
                    }
                    let point = normalized(value.location, size: size)
                    if model.tool == .pencil { draft?.points.append(point) }
                    draft?.end = point
                }
                .onEnded { value in
                    defer { draft = nil }
                    if arrangement != nil {
                        updateArrangement(by: value.translation, size: size, dragging: false)
                        return
                    }
                    let distance = hypot(value.translation.width, value.translation.height)
                    let start = normalized(value.startLocation, size: size)
                    // A freehand stroke can loop back to its starting point.
                    let isClick = distance < 3 && (draft?.points.allSatisfy {
                        hypot(($0.x - start.x) * size.width, ($0.y - start.y) * size.height) < 3
                    } ?? true)
                    if isClick, let hit = AnnotationArrangement.hit(
                        at: value.startLocation, marks: model.marks, selected: nil, size: size, pixels: pixels
                    ) {
                        model.selectedAnnotation = hit.id
                        return
                    }
                    if model.tool == .text {
                        annotationText = ""
                        textLocation = start
                        enteringText = true
                        return
                    }
                    guard var mark = draft else { return }
                    let end = normalized(value.location, size: size)
                    mark.end = end
                    if mark.tool == .pencil { mark.points.append(end) }
                    if [.pencil, .step].contains(mark.tool)
                        || ([.line, .arrow].contains(mark.tool) && distance >= 3)
                        || (mark.bounds.width * size.width >= 2 && mark.bounds.height * size.height >= 2) {
                        model.append(mark)
                    }
                }
            )
            .accessibilityLabel("Annotation canvas")
    }

    private func addText() {
        guard let location = textLocation else { return }
        let text = annotationText.trimmingCharacters(in: .whitespacesAndNewlines)
        textLocation = nil
        if !text.isEmpty {
            model.append(Mark(tool: .text, start: location, end: location, text: text, style: style, pixelScale: model.captureScale))
        }
    }

    private func normalized(_ point: CGPoint, size: CGSize) -> CGPoint {
        CGPoint(x: min(max(point.x / size.width, 0), 1), y: min(max(1 - point.y / size.height, 0), 1))
    }
}

private struct TranslationPopoverText: View {
    let text: String

    var body: some View {
        let font = NSFont.systemFont(ofSize: 14)
        let attributes: [NSAttributedString.Key: Any] = [.font: font]
        let source = text as NSString
        let maxWidth: CGFloat = 520
        let natural = source.boundingRect(with: CGSize(width: 10_000, height: 10_000),
                                          options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: attributes)
        let width = min(maxWidth, max(50, ceil(natural.width) + 4))
        let wrapped = source.boundingRect(with: CGSize(width: width, height: 10_000),
                                          options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: attributes)
        let label = Text(verbatim: text).font(.system(size: 14)).lineSpacing(3)
            .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            .frame(width: width, alignment: .leading)
        if wrapped.height * 1.2 > 245 {
            ScrollView { label }.frame(width: width + 13, height: 245)
        } else {
            label
        }
    }
}

private extension View {
    func at(_ rect: CGRect) -> some View {
        frame(width: max(0, rect.width), height: max(0, rect.height))
            .offset(x: rect.minX, y: rect.minY)
    }
}
