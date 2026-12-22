import CoreGraphics
import Foundation

struct AnnotationArrangement {
    enum Corner: CaseIterable {
        case topLeft, topRight, bottomLeft, bottomRight

        var left: Bool { self == .topLeft || self == .bottomLeft }
        var top: Bool { self == .topLeft || self == .topRight }

        func location(in viewRect: CGRect) -> CGPoint {
            CGPoint(x: left ? viewRect.minX : viewRect.maxX, y: top ? viewRect.minY : viewRect.maxY)
        }
    }

    let id: UUID
    let frame: CGRect
    let corner: Corner?
    let proportional: Bool

    static func hit(at point: CGPoint, marks: [Mark], selected: UUID?, size: CGSize, pixels: CGSize) -> Self? {
        if let mark = marks.first(where: { $0.id == selected }) {
            let frame = mark.arrangedBounds(in: pixels)
            let rect = frame.onImage(size)
            let nearest = Corner.allCases.map { corner in
                let anchor = corner.location(in: rect)
                return (corner, hypot(point.x - anchor.x, point.y - anchor.y))
            }.min { $0.1 < $1.1 }
            if let (corner, distance) = nearest, distance <= 9 {
                return Self(id: mark.id, frame: frame, corner: corner, proportional: mark.tool == .text || mark.tool == .step)
            }
        }
        let ordered = marks.filter(\.concealsText) + marks.filter { !$0.concealsText }
        guard let mark = ordered.reversed().first(where: { mark in
            let rect = mark.arrangedBounds(in: pixels).onImage(size)
            guard rect.insetBy(dx: -4, dy: -4).contains(point) else { return false }
            switch mark.tool {
            case .pencil, .line, .arrow, .rectangle:
                // Map the click back to the original stroke, including moves and resizes.
                let source = (mark.sourceFrame ?? mark.arrangedBounds(in: pixels)).pixels(in: pixels)
                guard !rect.isEmpty else { return false }
                let sx = source.width / rect.width
                let sy = source.height / rect.height
                let local = CGPoint(x: source.minX + (point.x - rect.minX) * sx,
                                    y: source.maxY - (point.y - rect.minY) * sy)
                let width = mark.style.strokeWidth * mark.pixelScale + 8 * min(sx, sy)
                return Markup.strokePath(for: mark, size: pixels)
                    .copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 10)
                    .contains(local)
            default:
                return true
            }
        }) else { return nil }
        return Self(id: mark.id, frame: mark.arrangedBounds(in: pixels), corner: nil, proportional: false)
    }

    func transformed(by translation: CGSize, viewSize: CGSize) -> CGRect {
        guard translation != .zero else { return frame }
        let dx = translation.width / viewSize.width
        let dy = -translation.height / viewSize.height
        guard let corner else {
            return CGRect(x: clamp(frame.minX + dx, upper: 1 - frame.width),
                          y: clamp(frame.minY + dy, upper: 1 - frame.height),
                          width: frame.width, height: frame.height)
        }

        let fixedX = corner.left ? frame.maxX : frame.minX
        let fixedY = corner.top ? frame.minY : frame.maxY
        let availableWidth = max(0.001, corner.left ? fixedX : 1 - fixedX)
        let availableHeight = max(0.001, corner.top ? 1 - fixedY : fixedY)
        let minimumWidth = min(frame.width, 12 / viewSize.width)
        let minimumHeight = min(frame.height, 12 / viewSize.height)
        let proposedWidth = frame.width + (corner.left ? -dx : dx)
        let proposedHeight = frame.height + (corner.top ? dy : -dy)
        let width: CGFloat
        let height: CGFloat
        if proportional {
            let sx = proposedWidth / frame.width
            let sy = proposedHeight / frame.height
            let goal = abs(1 - sx) > abs(1 - sy) ? sx : sy
            let limit = min(availableWidth / frame.width, availableHeight / frame.height)
            let floor = max(minimumWidth / frame.width, minimumHeight / frame.height)
            let scale = max(0.001, min(max(floor, goal), limit))
            width = frame.width * scale
            height = frame.height * scale
        } else {
            width = min(max(minimumWidth, proposedWidth), availableWidth)
            height = min(max(minimumHeight, proposedHeight), availableHeight)
        }
        return CGRect(x: corner.left ? fixedX - width : fixedX,
                      y: corner.top ? fixedY : fixedY - height,
                      width: width, height: height)
    }

    private func clamp(_ value: CGFloat, upper: CGFloat) -> CGFloat {
        max(0, min(value, upper))
    }
}
