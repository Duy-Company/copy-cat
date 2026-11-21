import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins
import CoreText

enum EditorTool: String, CaseIterable, Identifiable {
    case select = "Select Text"
    case arrange = "Move or Resize Annotation"
    case pencil = "Pencil"
    case text = "Text"
    case arrow = "Arrow"
    case rectangle = "Rectangle"
    case blur = "Blur"
    case step = "Numbered Step"

    var id: Self { self }
    var icon: String {
        switch self {
        case .select: "cursorarrow"
        case .arrange: "selection.pin.in.out"
        case .pencil: "pencil"
        case .text: "textformat"
        case .arrow: "arrow.up.right"
        case .rectangle: "rectangle"
        case .blur: "aqi.medium"
        case .step: "number.circle"
        }
    }
}

struct AnnotationStyle: Sendable {
    var color = Markup.orange
    var strokeWidth: CGFloat = 3
    var fontSize: CGFloat = 20
    var bold = true
    var italic = false
    var font: AnnotationFont = .system
}

enum AnnotationFont: String, CaseIterable, Identifiable, Sendable {
    case system = "Sans Serif"
    case serif = "Serif"
    case monospace = "Monospace"

    var id: Self { self }

    func makeFont(size: CGFloat, bold: Bool, italic: Bool) -> CTFont {
        let family = switch self {
        case .system: "Helvetica Neue"
        case .serif: "Georgia"
        case .monospace: "Menlo"
        }
        let base = CTFontCreateWithName(family as CFString, size, nil)
        var traits: CTFontSymbolicTraits = []
        if bold { traits.insert(.traitBold) }
        if italic { traits.insert(.traitItalic) }
        return CTFontCreateCopyWithSymbolicTraits(base, size, nil, traits, [.traitBold, .traitItalic]) ?? base
    }
}

struct Mark: Identifiable, Sendable {
    let id = UUID()
    let tool: EditorTool
    let start: CGPoint
    var end: CGPoint
    var step = 0
    var points: [CGPoint] = []
    var text = ""
    var style = AnnotationStyle()
    var pixelScale: CGFloat = 1
    var sourceFrame: CGRect?
    var frame: CGRect?

    var bounds: CGRect {
        CGRect(x: min(start.x, end.x), y: min(start.y, end.y),
               width: abs(start.x - end.x), height: abs(start.y - end.y))
    }

    var concealsText: Bool { tool == .blur }

    func arrangedBounds(in size: CGSize) -> CGRect {
        frame ?? sourceFrame ?? Markup.intrinsicBounds(for: self, size: size)
    }
}

extension CGRect {
    func pixels(in size: CGSize) -> CGRect {
        CGRect(x: minX * size.width, y: minY * size.height, width: width * size.width, height: height * size.height)
    }

    func normalized(in size: CGSize) -> CGRect {
        CGRect(x: minX / size.width, y: minY / size.height, width: width / size.width, height: height / size.height)
    }

    func onImage(_ size: CGSize) -> CGRect {
        CGRect(x: minX * size.width, y: (1 - maxY) * size.height, width: width * size.width, height: height * size.height)
    }
}

enum Markup {
    private static let ciContext = CIContext(options: [.cacheIntermediates: false])
    static let orange = CGColor(srgbRed: 0.94, green: 0.36, blue: 0.04, alpha: 1)

    static func render(_ image: CGImage, marks: [Mark]) -> CGImage? {
        guard !marks.isEmpty else { return image }
        let size = CGSize(width: image.width, height: image.height)
        let colorSpace = image.colorSpace?.model == .rgb ? image.colorSpace! : CGColorSpace(name: CGColorSpace.sRGB)!
        guard let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: colorSpace,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.draw(image, in: CGRect(origin: .zero, size: size))
        for mark in marks where mark.concealsText {
            let rect = mark.arrangedBounds(in: size).pixels(in: size).integral.intersection(CGRect(origin: .zero, size: size))
            guard !rect.isEmpty else { continue }
            guard let patch = blurredPatch(image, rect: rect) else { return nil }
            context.draw(patch, in: rect)
        }
        for mark in marks where !mark.concealsText {
            drawShape(mark, in: context, size: size)
        }
        return context.makeImage()
    }

    static func blurredPatch(_ image: CGImage, rect: CGRect) -> CGImage? {
        let region = CIImage(cgImage: image).cropped(to: rect).clampedToExtent()
        let pixels = CIFilter.pixellate()
        pixels.inputImage = region
        pixels.center = CGPoint(x: rect.midX, y: rect.midY)
        pixels.scale = Float(max(14, min(34, rect.height * 0.4)))
        let blur = CIFilter.gaussianBlur()
        blur.inputImage = pixels.outputImage
        blur.radius = 10
        guard let output = blur.outputImage else { return nil }
        return ciContext.createCGImage(output, from: rect)
    }

    static func intrinsicBounds(for mark: Mark, size: CGSize) -> CGRect {
        let stroke = mark.style.strokeWidth * mark.pixelScale
        let anchor = CGPoint(x: mark.start.x * size.width, y: mark.start.y * size.height)
        let bounds: CGRect
        switch mark.tool {
        case .pencil:
            let points = mark.points.isEmpty ? [mark.start] : mark.points
            let x = points.map(\.x)
            let y = points.map(\.y)
            bounds = CGRect(x: x.min()!, y: y.min()!, width: x.max()! - x.min()!, height: y.max()! - y.min()!)
                .pixels(in: size).insetBy(dx: -stroke / 2, dy: -stroke / 2)
        case .arrow:
            let end = CGPoint(x: mark.end.x * size.width, y: mark.end.y * size.height)
            let corners = arrowHead(from: anchor, to: end, stroke: stroke)
            let points = [anchor, end, corners.0, corners.1]
            let x = points.map(\.x)
            let y = points.map(\.y)
            bounds = CGRect(x: x.min()!, y: y.min()!, width: x.max()! - x.min()!, height: y.max()! - y.min()!)
                .insetBy(dx: -stroke / 2, dy: -stroke / 2)
        case .step:
            let radius = max(10, stroke * 2.8)
            bounds = CGRect(x: anchor.x - radius, y: anchor.y - radius, width: radius * 2, height: radius * 2)
        case .text:
            bounds = textLayout(mark, at: anchor, size: size).rect
        case .rectangle:
            bounds = mark.bounds.pixels(in: size).insetBy(dx: -stroke / 2, dy: -stroke / 2)
        case .blur, .select, .arrange:
            bounds = mark.bounds.pixels(in: size)
        }
        return bounds.normalized(in: size)
    }

    private static func arrowHead(from start: CGPoint, to end: CGPoint, stroke: CGFloat) -> (CGPoint, CGPoint) {
        let angle = atan2(end.y - start.y, end.x - start.x)
        let head = min(hypot(end.x - start.x, end.y - start.y) * 0.5, stroke * 4.6)
        return (CGPoint(x: end.x - head * cos(angle - 0.52), y: end.y - head * sin(angle - 0.52)),
                CGPoint(x: end.x - head * cos(angle + 0.52), y: end.y - head * sin(angle + 0.52)))
    }

    static func drawShape(_ mark: Mark, in context: CGContext, size: CGSize) {
        context.saveGState()
        defer { context.restoreGState() }
        if let frame = mark.frame, let source = mark.sourceFrame, !source.isEmpty {
            let target = frame.pixels(in: size)
            let original = source.pixels(in: size)
            context.translateBy(x: target.minX, y: target.minY)
            context.scaleBy(x: target.width / original.width, y: target.height / original.height)
            context.translateBy(x: -original.minX, y: -original.minY)
        }
        let stroke = mark.style.strokeWidth * mark.pixelScale
        let start = CGPoint(x: mark.start.x * size.width, y: mark.start.y * size.height)
        let end = CGPoint(x: mark.end.x * size.width, y: mark.end.y * size.height)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.setStrokeColor(mark.style.color)
        context.setLineWidth(stroke)
        switch mark.tool {
        case .pencil:
            if mark.points.count < 2 {
                context.setFillColor(mark.style.color)
                context.fillEllipse(in: CGRect(x: start.x - stroke / 2, y: start.y - stroke / 2, width: stroke, height: stroke))
            } else {
                let points = mark.points.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }
                context.addLines(between: points)
                context.strokePath()
            }
        case .text:
            drawText(mark, at: start, in: context, size: size)
        case .arrow:
            let corners = arrowHead(from: start, to: end, stroke: stroke)
            context.move(to: start)
            context.addLine(to: end)
            context.move(to: corners.0)
            context.addLine(to: end)
            context.addLine(to: corners.1)
            context.strokePath()
        case .rectangle:
            context.stroke(mark.bounds.pixels(in: size))
        case .step:
            let radius = max(10, stroke * 2.8)
            let circle = CGRect(x: start.x - radius, y: start.y - radius, width: radius * 2, height: radius * 2)
            context.setFillColor(mark.style.color)
            context.fillEllipse(in: circle)
            let label = NSAttributedString(string: "\(mark.step)", attributes: [
                .font: CTFontCreateWithName("HelveticaNeue-Bold" as CFString, radius * 1.17, nil),
                .foregroundColor: CGColor(gray: 1, alpha: 1)
            ])
            let line = CTLineCreateWithAttributedString(label)
            let box = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
            context.textMatrix = .identity
            context.textPosition = CGPoint(x: start.x - box.midX, y: start.y - box.midY)
            CTLineDraw(line, context)
        case .select, .arrange, .blur:
            break
        }
    }

    private static func textLayout(_ mark: Mark, at point: CGPoint, size: CGSize) -> (frame: CTFrame, rect: CGRect) {
        let fontSize = mark.style.fontSize * mark.pixelScale
        let font = mark.style.font.makeFont(size: fontSize, bold: mark.style.bold, italic: mark.style.italic)
        let text = NSAttributedString(string: mark.text, attributes: [
            .font: font, .foregroundColor: mark.style.color
        ])
        let framesetter = CTFramesetterCreateWithAttributedString(text)
        let availableWidth = min(size.width, max(fontSize * 3, size.width - point.x))
        let measured = CTFramesetterSuggestFrameSizeWithConstraints(framesetter, CFRange(), nil,
                                                                  CGSize(width: availableWidth, height: .greatestFiniteMagnitude), nil)
        let width = min(availableWidth, ceil(measured.width) + 2)
        let height = max(ceil(measured.height) + 2, fontSize)
        let rect = CGRect(x: max(0, min(point.x, size.width - width)),
                          y: max(0, point.y - height), width: max(1, width), height: height)
        let path = CGPath(rect: rect, transform: nil)
        return (CTFramesetterCreateFrame(framesetter, CFRange(), path, nil), rect)
    }

    private static func drawText(_ mark: Mark, at point: CGPoint, in context: CGContext, size: CGSize) {
        context.textMatrix = .identity
        CTFrameDraw(textLayout(mark, at: point, size: size).frame, context)
    }
}
