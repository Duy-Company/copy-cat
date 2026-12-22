import AppKit
import SwiftUI

struct OCRSelection: Equatable {
    let text: String
    let rects: [CGRect]

    var anchor: CGRect { rects.last ?? .zero }
}

struct OCRSelectionSurface: NSViewRepresentable {
    let lines: [OCRLine]
    let selection: OCRSelection?
    let update: (OCRSelection?, Bool) -> Void
    let copy: (String) -> Void
    let beginAnnotation: (CGPoint) -> Bool
    let dragAnnotation: (CGSize, Bool) -> Void

    func makeNSView(context: Context) -> Surface { Surface() }

    func updateNSView(_ view: Surface, context: Context) {
        if lines.map(\.id) != view.lines.map(\.id) {
            view.lines = lines
            view.window?.invalidateCursorRects(for: view)
        }
        view.selection = selection
        view.update = update
        view.copySelection = copy
        view.beginAnnotation = beginAnnotation
        view.dragAnnotation = dragAnnotation
    }

    final class Surface: NSView {
        struct Position: Comparable {
            let line: Int
            let character: Int

            static func < (lhs: Self, rhs: Self) -> Bool {
                lhs.line == rhs.line ? lhs.character < rhs.character : lhs.line < rhs.line
            }
        }

        var lines: [OCRLine] = []
        var selection: OCRSelection?
        var update: ((OCRSelection?, Bool) -> Void)?
        var copySelection: ((String) -> Void)?
        var beginAnnotation: ((CGPoint) -> Bool)?
        var dragAnnotation: ((CGSize, Bool) -> Void)?
        private var annotationOrigin: CGPoint?
        private var start: Position?

        override var isFlipped: Bool { true }
        override var acceptsFirstResponder: Bool { true }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func resetCursorRects() {
            super.resetCursorRects()
            for line in lines { addCursorRect(line.bounds.onImage(bounds.size), cursor: .iBeam) }
        }

        override func mouseDown(with event: NSEvent) {
            window?.makeFirstResponder(self)
            let point = convert(event.locationInWindow, from: nil)
            annotationOrigin = beginAnnotation?(point) == true ? point : nil
            start = annotationOrigin == nil ? position(at: point, extending: false) : nil
            update?(nil, start != nil)
        }

        override func mouseDragged(with event: NSEvent) {
            extendSelection(to: convert(event.locationInWindow, from: nil), dragging: true)
        }

        override func mouseUp(with event: NSEvent) {
            extendSelection(to: convert(event.locationInWindow, from: nil), dragging: false)
            start = nil
            annotationOrigin = nil
        }

        @objc func copy(_ sender: Any?) {
            if let selection { copySelection?(selection.text) }
        }

        override func selectAll(_ sender: Any?) {
            guard let last = lines.last else { return }
            publish(from: Position(line: 0, character: 0), to: Position(line: lines.count - 1, character: last.text.count))
        }

        override func menu(for event: NSEvent) -> NSMenu? {
            guard selection != nil else { return nil }
            let menu = NSMenu()
            let item = NSMenuItem(title: "Copy", action: #selector(copy(_:)), keyEquivalent: "")
            item.target = self
            menu.addItem(item)
            return menu
        }

        private func extendSelection(to point: CGPoint, dragging: Bool) {
            if let origin = annotationOrigin {
                dragAnnotation?(CGSize(width: point.x - origin.x, height: point.y - origin.y), dragging)
                return
            }
            guard let start, let end = position(at: point, extending: true) else {
                update?(nil, false)
                return
            }
            if end == start { update?(nil, dragging) }
            else { publish(from: min(start, end), to: max(start, end), dragging: dragging) }
        }

        private func position(at point: CGPoint, extending: Bool) -> Position? {
            let rects = lines.map { $0.bounds.onImage(bounds.size) }
            let indexes = rects.indices.filter { index in
                extending || rects[index].insetBy(dx: -3, dy: -3).contains(point)
            }
            guard let index = indexes.min(by: { distance(point, from: rects[$0]) < distance(point, from: rects[$1]) }) else { return nil }
            let line = lines[index]
            let x = point.x / max(1, bounds.width)
            let length = line.text.count
            let closest = edges(in: line).enumerated().min { abs($0.element - x) < abs($1.element - x) }?.offset ?? 0
            return Position(line: index, character: min(closest, length))
        }

        private func distance(_ point: CGPoint, from rect: CGRect) -> CGFloat {
            let vertical = max(rect.minY - point.y, point.y - rect.maxY, 0)
            let horizontal = max(rect.minX - point.x, point.x - rect.maxX, 0)
            return vertical * 3 + horizontal
        }

        private func publish(from first: Position, to last: Position, dragging: Bool = false) {
            var text: [String] = []
            var rects: [CGRect] = []
            for index in first.line...last.line {
                let line = lines[index]
                let characters = Array(line.text)
                let lower = index == first.line ? first.character : 0
                let upper = index == last.line ? last.character : characters.count
                guard lower < upper else { continue }
                text.append(String(characters[lower..<upper]))
                let x = edges(in: line)
                rects.append(CGRect(x: min(x[lower], x[upper]), y: line.bounds.minY,
                                    width: abs(x[upper] - x[lower]), height: line.bounds.height))
            }
            let value = text.isEmpty ? nil : OCRSelection(text: text.joined(separator: "\n"), rects: rects)
            selection = value
            update?(value, dragging)
        }

        private func edges(in line: OCRLine) -> [CGFloat] {
            let count = line.text.count
            guard count > 0 else { return [line.bounds.minX] }
            var anchors: [Int: CGFloat] = [0: line.bounds.minX, count: line.bounds.maxX]
            for word in line.words {
                guard let range = Range(word.range, in: line.text) else { continue }
                let start = line.text.distance(from: line.text.startIndex, to: range.lowerBound)
                let end = line.text.distance(from: line.text.startIndex, to: range.upperBound)
                anchors[start] = word.bounds.minX
                anchors[end] = word.bounds.maxX
            }
            let keys = anchors.keys.sorted()
            var result = Array(repeating: line.bounds.minX, count: count + 1)
            for (lower, upper) in zip(keys, keys.dropFirst()) {
                let from = anchors[lower] ?? line.bounds.minX
                let to = anchors[upper] ?? line.bounds.maxX
                for index in lower...upper {
                    result[index] = from + (to - from) * CGFloat(index - lower) / CGFloat(upper - lower)
                }
            }
            return result
        }
    }
}
