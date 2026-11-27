import AppKit
import ScreenCaptureKit

enum ScreenCapture {
    static func systemRect(_ selection: CGRect, primaryTop: CGFloat) -> CGRect {
        CGRect(x: selection.minX, y: primaryTop - selection.maxY, width: selection.width, height: selection.height)
    }

    @MainActor
    static func take(_ rectangle: CGRect) async throws -> CapturedScreen {
        let primaryTop = NSScreen.screens.first?.frame.maxY ?? 0
        let displays = NSScreen.screens.map { (screen: $0, frame: systemRect($0.frame, primaryTop: primaryTop)) }
        let display = displays.first { $0.frame.contains(rectangle) }
        let scale = display?.screen.backingScaleFactor ?? displays.filter {
            $0.frame.intersects(rectangle)
        }.map(\.screen.backingScaleFactor).max() ?? 1
        let pixels = CGRect(x: rectangle.minX * scale, y: rectangle.minY * scale,
                            width: rectangle.width * scale, height: rectangle.height * scale).integral
        let aligned = CGRect(x: pixels.minX / scale, y: pixels.minY / scale,
                             width: pixels.width / scale, height: pixels.height / scale)
        let image: CGImage
        if #available(macOS 26, *) {
            let configuration = SCScreenshotConfiguration()
            configuration.width = Int(pixels.width)
            configuration.height = Int(pixels.height)
            configuration.showsCursor = false
            configuration.dynamicRange = .sdr
            let output = try await SCScreenshotManager.captureScreenshot(rect: aligned, configuration: configuration)
            guard let captured = output.sdrImage else { throw CocoaError(.fileReadUnknown) }
            image = captured
        } else if let display,
                  let id = display.screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
                  let screen = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                      .displays.first(where: { $0.displayID == id.uint32Value }) {
            let configuration = SCStreamConfiguration()
            configuration.sourceRect = aligned.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)
            configuration.width = Int(pixels.width)
            configuration.height = Int(pixels.height)
            configuration.showsCursor = false
            image = try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(display: screen, excludingWindows: []),
                                                               configuration: configuration)
        } else {
            image = try await SCScreenshotManager.captureImage(in: aligned)
        }
        return CapturedScreen(image: image, scale: CGFloat(image.width) / aligned.width)
    }
}

struct CapturedScreen {
    let image: CGImage
    let scale: CGFloat
}

@MainActor
final class RegionPicker {
    private var overlays: [PickerWindow] = []
    private var input: Any?
    private var anchor: CGPoint?
    private var destination: CGPoint?
    private var pointer = NSEvent.mouseLocation
    private var moveOrigin: CGPoint?
    private var mouseBeforeMove: CGPoint?
    private weak var previousWindow: NSWindow?
    private var completion: ((CGRect?) -> Void)?
    private var primaryTop: CGFloat = 0

    var isRunning: Bool { completion != nil }
    private var selection: CGRect? {
        guard let anchor, let destination else { return nil }
        return CGRect(x: min(anchor.x, destination.x), y: min(anchor.y, destination.y),
                      width: abs(anchor.x - destination.x), height: abs(anchor.y - destination.y))
    }

    func begin(completion: @escaping (CGRect?) -> Void) {
        guard !NSScreen.screens.isEmpty else { completion(nil); return }
        self.completion = completion
        primaryTop = NSScreen.screens.first?.frame.maxY ?? 0
        pointer = NSEvent.mouseLocation
        previousWindow = NSApp.keyWindow
        for screen in NSScreen.screens {
            let window = PickerWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.backgroundColor = .clear
            window.isOpaque = false
            window.hasShadow = false
            window.level = .screenSaver
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            window.acceptsMouseMovedEvents = true
            window.isReleasedWhenClosed = false
            let surface = PickerSurface(frame: CGRect(origin: .zero, size: screen.frame.size))
            window.contentView = surface
            window.setFrame(screen.frame, display: false)
            window.orderFrontRegardless()
            overlays.append(window)
        }
        NSApp.activate()
        (overlays.first { $0.frame.contains(pointer) } ?? overlays.first)?.makeKey()
        input = NSEvent.addLocalMonitorForEvents(matching: [
            .keyDown, .keyUp, .flagsChanged, .mouseMoved, .leftMouseDown, .leftMouseDragged, .leftMouseUp, .rightMouseDown
        ]) { [weak self] event in
            guard let self else { return event }
            return self.handle(event)
        }
        refresh()
    }

    private func handle(_ event: NSEvent) -> NSEvent? {
        switch event.type {
        case .keyDown where event.keyCode == 53, .rightMouseDown:
            finish(nil)
        case .keyDown where event.keyCode == 49:
            if let anchor, moveOrigin == nil {
                moveOrigin = anchor
                mouseBeforeMove = pointer
            }
        case .keyUp where event.keyCode == 49:
            moveOrigin = nil
            mouseBeforeMove = nil
        case .leftMouseDown:
            pointer = NSEvent.mouseLocation
            anchor = pointer
            destination = pointer
            refresh()
        case .mouseMoved, .leftMouseDragged, .flagsChanged, .leftMouseUp:
            pointer = NSEvent.mouseLocation
            if let origin = moveOrigin, let mouse = mouseBeforeMove, let anchor, let destination {
                let next = CGPoint(x: origin.x + pointer.x - mouse.x, y: origin.y + pointer.y - mouse.y)
                self.anchor = next
                self.destination = CGPoint(x: destination.x + next.x - anchor.x, y: destination.y + next.y - anchor.y)
            } else if let anchor {
                destination = pointer
                if event.modifierFlags.contains(.shift) {
                    let dx = pointer.x - anchor.x
                    let dy = pointer.y - anchor.y
                    let extent = min(abs(dx), abs(dy))
                    destination = CGPoint(x: anchor.x + (dx < 0 ? -extent : extent),
                                          y: anchor.y + (dy < 0 ? -extent : extent))
                }
            }
            if event.type == .leftMouseUp, let selection {
                if selection.width >= 3, selection.height >= 3 {
                    finish(ScreenCapture.systemRect(selection, primaryTop: primaryTop))
                } else {
                    anchor = nil
                    destination = nil
                    moveOrigin = nil
                    mouseBeforeMove = nil
                    refresh()
                }
            } else { refresh() }
        default:
            break
        }
        return nil
    }

    private func refresh() {
        for window in overlays {
            guard let surface = window.contentView as? PickerSurface else { continue }
            surface.pointer = CGPoint(x: pointer.x - window.frame.minX, y: pointer.y - window.frame.minY)
            surface.selection = selection?.offsetBy(dx: -window.frame.minX, dy: -window.frame.minY)
            surface.needsDisplay = true
        }
    }

    func finish(_ area: CGRect?) {
        guard let callback = completion else { return }
        completion = nil
        if let input { NSEvent.removeMonitor(input) }
        input = nil
        overlays.forEach { $0.orderOut(nil) }
        overlays.removeAll()
        anchor = nil
        destination = nil
        moveOrigin = nil
        mouseBeforeMove = nil
        if area == nil, let previousWindow, previousWindow.isVisible, !previousWindow.isMiniaturized {
            previousWindow.makeKey()
        }
        previousWindow = nil
        callback(area)
    }
}

private class PickerWindow: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

private final class PickerSurface: NSView {
    var pointer: CGPoint = .zero
    var selection: CGRect?
    private let accent = NSColor(srgbRed: 1, green: 0.75, blue: 0.27, alpha: 1)

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let dimmer = CGMutablePath()
        dimmer.addRect(bounds)
        if let selection { dimmer.addRect(bounds.intersection(selection)) }
        context.addPath(dimmer)
        context.setFillColor(NSColor.black.withAlphaComponent(0.29).cgColor)
        context.fillPath(using: .evenOdd)
        if let selection, selection.width > 0, selection.height > 0 {
            context.setStrokeColor(accent.cgColor)
            context.setLineWidth(1)
            context.stroke(selection)
        }
        guard bounds.contains(pointer) else { return }
        let label = selection.map { "\(Int($0.width.rounded())) × \(Int($0.height.rounded()))" } ?? "Drag to capture  ·  Esc to cancel"
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium), .foregroundColor: NSColor.white
        ]
        let text = NSAttributedString(string: label, attributes: attributes)
        let size = text.size()
        let x = min(max(8, pointer.x + 17), bounds.maxX - size.width - 30)
        let y = min(max(8, pointer.y - 31), bounds.maxY - size.height - 20)
        let pill = CGRect(x: x, y: y, width: size.width + 20, height: size.height + 10)
        NSColor.black.withAlphaComponent(0.84).setFill()
        NSBezierPath(roundedRect: pill, xRadius: 7, yRadius: 7).fill()
        text.draw(at: CGPoint(x: x + 10, y: y + 5))
    }
}
