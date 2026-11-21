import AppKit
import CoreText
import ImageIO
import UniformTypeIdentifiers

let width = 600
let height = 310
let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                        space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
let amber = CGColor(srgbRed: 0.98, green: 0.68, blue: 0.22, alpha: 1)

context.setFillColor(CGColor(gray: 1, alpha: 1))
context.fill(CGRect(x: 0, y: 0, width: width, height: height))
let header = CGRect(x: 24, y: 224, width: 552, height: 61)
context.setFillColor(CGColor(srgbRed: 1, green: 0.96, blue: 0.88, alpha: 1))
context.addPath(CGPath(roundedRect: header, cornerWidth: 14, cornerHeight: 14, transform: nil))
context.fillPath()

let message = NSAttributedString(string: "Drag Copy Cat into Applications", attributes: [
    .font: NSFont.systemFont(ofSize: 19, weight: .semibold),
    .foregroundColor: CGColor(srgbRed: 0.15, green: 0.12, blue: 0.08, alpha: 1)
])
let line = CTLineCreateWithAttributedString(message)
context.textPosition = CGPoint(x: (CGFloat(width) - CTLineGetBoundsWithOptions(line, []).width) / 2, y: 247)
CTLineDraw(line, context)

context.setStrokeColor(amber)
context.setLineWidth(5)
context.setLineCap(.round)
context.setLineJoin(.round)
context.move(to: CGPoint(x: 264, y: 125))
context.addLine(to: CGPoint(x: 335, y: 125))
context.move(to: CGPoint(x: 322, y: 137))
context.addLine(to: CGPoint(x: 335, y: 125))
context.addLine(to: CGPoint(x: 322, y: 113))
context.strokePath()

let file = URL(fileURLWithPath: CommandLine.arguments[1]) as CFURL
let writer = CGImageDestinationCreateWithURL(file, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(writer, context.makeImage()!, nil)
if !CGImageDestinationFinalize(writer) { exit(1) }
