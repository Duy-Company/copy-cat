import CoreGraphics
import CoreText
import Foundation

enum ScreenshotFrameStyle: String, CaseIterable, Identifiable, Sendable {
    case none, minimal, gradient, night, window, browser, paper

    var id: Self { self }

    var name: String {
        switch self {
        case .none: "No Frame"
        case .minimal: "Minimal"
        case .gradient: "Gradient"
        case .night: "Night"
        case .window: "Window"
        case .browser: "Browser"
        case .paper: "Paper"
        }
    }

    var icon: String {
        switch self {
        case .none: "rectangle"
        case .minimal: "rectangle.inset.filled"
        case .gradient: "circle.lefthalf.filled"
        case .night: "moon"
        case .window: "macwindow"
        case .browser: "globe"
        case .paper: "photo"
        }
    }
}

struct ScreenshotFrame: Equatable, Sendable {
    static let paddingRange = 8...160
    static let defaultPadding = 32

    let style: ScreenshotFrameStyle
    let padding: Int
    let shadow: Bool

    init(style: ScreenshotFrameStyle, padding: Int, shadow: Bool) {
        self.style = style
        self.padding = style == .none ? 0 : min(max(padding, Self.paddingRange.lowerBound), Self.paddingRange.upperBound)
        self.shadow = style != .none && shadow
    }

    func layout(for size: CGSize, scale: CGFloat) -> Layout {
        Layout(frame: self, size: size, scale: scale)
    }

    struct Layout: Sendable {
        let frame: ScreenshotFrame
        let scale: CGFloat
        let imageRect: CGRect
        let shellRect: CGRect
        let size: CGSize
        let chromeHeight: CGFloat
        let radius: CGFloat

        var imageTopRadius: CGFloat { chromeHeight == 0 ? radius : 0 }

        init(frame: ScreenshotFrame, size: CGSize, scale: CGFloat) {
            self.frame = frame
            self.scale = scale
            let padding = (CGFloat(frame.padding) * scale).rounded()
            let mat = frame.style == .paper ? (4 * scale).rounded() : 0
            let bottomMat = frame.style == .paper ? (7 * scale).rounded() : 0
            let bar: CGFloat
            switch frame.style {
            case .window: bar = 29
            case .browser: bar = 39
            default: bar = 0
            }
            chromeHeight = min(bar * scale, size.width * 0.24).rounded(.down)
            imageRect = CGRect(x: padding + mat, y: padding + mat + chromeHeight,
                               width: size.width, height: size.height)
            shellRect = CGRect(x: padding, y: padding, width: size.width + 2 * mat,
                               height: size.height + chromeHeight + mat + bottomMat)
            self.size = CGSize(width: shellRect.maxX + padding, height: shellRect.maxY + padding)
            radius = frame.style == .none || frame.style == .paper ? 0 : min(9 * scale, size.width / 2, size.height / 2)
        }

        func render(_ image: CGImage, title: String) -> CGImage? {
            guard frame.style != .none else { return image }
            let colorSpace = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? Self.sRGB
            guard let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height),
                                          bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            context.translateBy(x: 0, y: size.height)
            context.scaleBy(x: 1, y: -1)
            drawDecoration(in: context, title: title)
            context.addPath(shellPath)
            context.clip()
            context.translateBy(x: imageRect.minX, y: imageRect.maxY)
            context.scaleBy(x: 1, y: -1)
            context.interpolationQuality = .none
            context.draw(image, in: CGRect(origin: .zero, size: imageRect.size))
            return context.makeImage()
        }

        // Both the editor Canvas and the PNG renderer supply a top-left origin.
        func drawDecoration(in context: CGContext, title: String) {
            guard frame.style != .none else { return }
            context.saveGState()
            context.clip(to: CGRect(origin: .zero, size: size))
            drawBackground(in: context)
            context.addPath(shellPath)
            context.setFillColor(Self.color(0xffffff))
            if frame.shadow {
                let blur = min(17 * scale, imageRect.minX * 0.65)
                context.setShadow(offset: CGSize(width: 0, height: -blur * 0.43),
                                  blur: blur, color: Self.color(0x111729, alpha: 0.32))
            }
            context.fillPath()
            context.setShadow(offset: .zero, blur: 0, color: nil)
            if frame.style == .night {
                context.addPath(shellPath)
                context.setStrokeColor(Self.color(0x78bfeb))
                context.setLineWidth(1.4 * scale)
                context.strokePath()
            } else if frame.style == .paper {
                context.setStrokeColor(Self.color(0xaba294, alpha: 0.45))
                context.setLineWidth(scale)
                context.stroke(imageRect.insetBy(dx: -scale / 2, dy: -scale / 2))
            }
            if chromeHeight > 0 { drawChrome(in: context, title: title) }
            context.restoreGState()
        }

        private var shellPath: CGPath {
            CGPath(roundedRect: shellRect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        }

        private func drawBackground(in context: CGContext) {
            let bounds = CGRect(origin: .zero, size: size)
            switch frame.style {
            case .none: break
            case .minimal: Self.fill(bounds, 0xeceae7, in: context)
            case .gradient:
                let gradient = CGGradient(colorsSpace: Self.sRGB,
                                          colors: [Self.color(0x74c6f5), Self.color(0x9b8aee), Self.color(0xf2aed5)] as CFArray,
                                          locations: [0, 0.55, 1])!
                context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: size.width, y: size.height),
                                           options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
                let glow = CGGradient(colorsSpace: Self.sRGB,
                                      colors: [Self.color(0xffcf9d, alpha: 0.9), Self.color(0xffcf9d, alpha: 0)] as CFArray,
                                      locations: nil)!
                let corner = CGPoint(x: size.width, y: 0)
                context.drawRadialGradient(glow, startCenter: corner, startRadius: 0, endCenter: corner,
                                           endRadius: min(size.width, size.height) * 0.9, options: [])
            case .night:
                Self.fill(bounds, 0x192334, in: context)
                context.setStrokeColor(Self.color(0xacc8e0, alpha: 0.16))
                context.setLineWidth(0.6 * scale)
                let spacing = max(16 * scale, max(size.width, size.height) / 180)
                for x in stride(from: spacing, to: size.width, by: spacing) {
                    context.move(to: CGPoint(x: x, y: 0))
                    context.addLine(to: CGPoint(x: x, y: size.height))
                }
                for y in stride(from: spacing, to: size.height, by: spacing) {
                    context.move(to: CGPoint(x: 0, y: y))
                    context.addLine(to: CGPoint(x: size.width, y: y))
                }
                context.strokePath()
            case .window: Self.fill(bounds, 0xb7d3e8, in: context)
            case .browser: Self.fill(bounds, 0xd4e4cf, in: context)
            case .paper:
                Self.fill(bounds, 0xe8d5b6, in: context)
                context.setStrokeColor(Self.color(0x8f7254, alpha: 0.11))
                context.setLineWidth(0.65 * scale)
                let spacing = max(4 * scale, max(size.width, size.height) / 135)
                for (row, y) in stride(from: spacing, to: size.height, by: spacing).enumerated() {
                    let start = CGFloat((row * 17) % 13) / 13 * spacing
                    for (column, x) in stride(from: start, to: size.width, by: spacing * 1.35).enumerated() {
                        let length = CGFloat(1 + (row + column * 3) % 4) * spacing / 9
                        context.move(to: CGPoint(x: x, y: y))
                        context.addLine(to: CGPoint(x: x + length, y: y + length / 3))
                    }
                }
                context.strokePath()
            }
        }

        private func drawChrome(in context: CGContext, title: String) {
            context.saveGState()
            context.addPath(shellPath)
            context.clip()
            let bar = CGRect(x: shellRect.minX, y: shellRect.minY, width: shellRect.width, height: chromeHeight)
            let unit = chromeHeight / (frame.style == .window ? 29 : 39)
            Self.fill(bar, 0xe8eaed, in: context)
            Self.fill(CGRect(x: bar.minX, y: bar.maxY - unit, width: bar.width, height: unit), 0xc9ced4, in: context)
            if frame.style == .window {
                for (index, color) in [0xff5f57, 0xfebc2e, 0x28c840].enumerated() {
                    let dot = CGRect(x: bar.minX + (10 + CGFloat(index) * 15) * unit,
                                     y: bar.midY - 4.5 * unit, width: 9 * unit, height: 9 * unit)
                    context.setFillColor(Self.color(color))
                    context.fillEllipse(in: dot)
                }
                let titleWidth = bar.width - 72 * unit
                if titleWidth >= 24 * unit {
                    Self.drawLabel(title, at: CGPoint(x: bar.midX + 24 * unit, y: bar.midY + 3.5 * unit), size: 11 * unit,
                                   width: titleWidth, color: 0x252c34, centered: true, in: context)
                }
            } else {
                let tab = CGRect(x: bar.minX + 10 * unit, y: bar.minY + 4 * unit,
                                 width: min(76 * unit, bar.width * 0.4), height: 18 * unit)
                Self.fillRounded(tab, radius: 4 * unit, color: 0xf8f9fa, in: context)
                Self.fill(CGRect(x: bar.minX, y: bar.minY + 16 * unit, width: bar.width, height: 22 * unit),
                          0xf8f9fa, in: context)
                let address = CGRect(x: bar.minX + 29 * unit, y: bar.minY + 21 * unit,
                                     width: bar.width - 41 * unit, height: 12 * unit)
                Self.fillRounded(address, radius: 6 * unit, color: 0xe6eaed, in: context)
                let x = bar.minX + 12 * unit
                context.setStrokeColor(Self.color(0x4c5762))
                context.setLineWidth(unit)
                context.move(to: CGPoint(x: x + 3 * unit, y: address.midY - 3 * unit))
                context.addLine(to: CGPoint(x: x, y: address.midY))
                context.addLine(to: CGPoint(x: x + 3 * unit, y: address.midY + 3 * unit))
                context.move(to: CGPoint(x: x, y: address.midY))
                context.addLine(to: CGPoint(x: x + 8 * unit, y: address.midY))
                context.strokePath()
            }
            context.restoreGState()
        }

        fileprivate static let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

        fileprivate static func color(_ rgb: Int, alpha: CGFloat = 1) -> CGColor {
            CGColor(srgbRed: CGFloat((rgb >> 16) & 255) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                    blue: CGFloat(rgb & 255) / 255, alpha: alpha)
        }

        fileprivate static func fill(_ rect: CGRect, _ color: Int, in context: CGContext) {
            context.setFillColor(Self.color(color))
            context.fill(rect)
        }

        fileprivate static func fillRounded(_ rect: CGRect, radius: CGFloat, color: Int, in context: CGContext) {
            context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
            context.setFillColor(Self.color(color))
            context.fillPath()
        }

        fileprivate static func drawLabel(_ text: String, at point: CGPoint, size: CGFloat, width: CGFloat,
                                          color: Int, centered: Bool = false, in context: CGContext) {
            let font = CTFontCreateUIFontForLanguage(.system, size, nil) ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
            let attributes: [String: Any] = [
                kCTFontAttributeName as String: font,
                kCTForegroundColorAttributeName as String: Self.color(color)
            ]
            let line = CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, text as CFString, attributes as CFDictionary))
            let ellipsis = CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, "…" as CFString, attributes as CFDictionary))
            guard let visible = CTLineCreateTruncatedLine(line, width, .end, ellipsis) else { return }
            let offset = centered ? CGFloat(CTLineGetTypographicBounds(visible, nil, nil, nil)) / 2 : 0
            context.saveGState()
            context.translateBy(x: point.x - offset, y: point.y)
            context.scaleBy(x: 1, y: -1)
            context.textMatrix = .identity
            context.textPosition = .zero
            CTLineDraw(visible, context)
            context.restoreGState()
        }
    }
}

extension ScreenshotFrame {
    static let exampleImage: CGImage? = {
        let width = 360
        let height = 216
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: Layout.sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        Layout.fill(CGRect(x: 0, y: 0, width: width, height: height), 0xffffff, in: context)
        Layout.fill(CGRect(x: 0, y: 0, width: 89, height: height), 0xf1f5f7, in: context)
        Layout.drawLabel("Studio", at: CGPoint(x: 14, y: 26), size: 16, width: 69, color: 0x163d45, in: context)
        Layout.fillRounded(CGRect(x: 7, y: 42, width: 75, height: 22), radius: 4, color: 0xd6efeb, in: context)
        for (index, name) in ["Projects", "Tasks", "Calendar"].enumerated() {
            Layout.drawLabel(name, at: CGPoint(x: 14, y: 57 + CGFloat(index) * 24),
                             size: 11, width: 63, color: 0x314954, in: context)
        }
        Layout.drawLabel("Project overview", at: CGPoint(x: 104, y: 32), size: 20, width: 244, color: 0x1a2a36, in: context)
        for (index, label) in ["Tasks  12", "In progress  5", "Done  7"].enumerated() {
            let x = 104 + CGFloat(index) * 83
            Layout.fillRounded(CGRect(x: x, y: 44, width: 76, height: 28), radius: 4, color: 0xf2f5f7, in: context)
            Layout.drawLabel(label, at: CGPoint(x: x + 5, y: 62), size: 10, width: 68, color: 0x314954, in: context)
        }
        Layout.fillRounded(CGRect(x: 104, y: 80, width: 242, height: 69), radius: 5, color: 0xf2faf8, in: context)
        Layout.drawLabel("Progress", at: CGPoint(x: 111, y: 96), size: 11, width: 110, color: 0x285955, in: context)
        let trend = [CGPoint(x: 112, y: 139), CGPoint(x: 149, y: 130), CGPoint(x: 188, y: 133),
                     CGPoint(x: 232, y: 116), CGPoint(x: 274, y: 121), CGPoint(x: 337, y: 103)]
        context.setStrokeColor(Layout.color(0x12968c))
        context.setLineWidth(2)
        context.addLines(between: trend)
        context.strokePath()
        for (index, label) in ["Finalize design", "Prepare release"].enumerated() {
            let y = 162 + CGFloat(index) * 24
            Layout.fillRounded(CGRect(x: 105, y: y, width: 11, height: 11), radius: 2, color: 0xa7ded6, in: context)
            Layout.drawLabel(label, at: CGPoint(x: 124, y: y + 10), size: 11, width: 200, color: 0x314954, in: context)
        }
        return context.makeImage()
    }()
}
