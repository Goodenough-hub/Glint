import Foundation

/// 每次从按下时的矩形计算，鼠标越界再移回时不会累计位移误差。
public struct CaptureDrag {
    public enum Kind: Equatable {
        case new, move, horizontal, vertical, corner
    }

    public let start: CGPoint
    public let selection: CGRect
    public let kind: Kind

    public init(start: CGPoint, selection: CGRect) {
        self.start = start
        self.selection = selection
        guard !selection.isEmpty, selection.insetBy(dx: -8, dy: -8).contains(start) else {
            kind = .new
            return
        }
        let x = min(abs(start.x - selection.minX), abs(start.x - selection.maxX))
        let y = min(abs(start.y - selection.minY), abs(start.y - selection.maxY))
        let side = x <= min(8, selection.width / 3) || start.x < selection.minX || start.x > selection.maxX
        let end = y <= min(8, selection.height / 3) || start.y < selection.minY || start.y > selection.maxY
        switch (side, end) {
        case (true, true): kind = .corner
        case (true, false): kind = .horizontal
        case (false, true): kind = .vertical
        case (false, false): kind = .move
        }
    }

    public func rect(at point: CGPoint, in bounds: CGRect) -> CGRect {
        let dx = point.x - start.x, dy = point.y - start.y
        switch kind {
        case .new:
            return CGRect(x: start.x, y: start.y, width: dx, height: dy).standardized.intersection(bounds)
        case .move:
            return selection.offsetBy(
                dx: min(max(dx, bounds.minX - selection.minX), bounds.maxX - selection.maxX),
                dy: min(max(dy, bounds.minY - selection.minY), bounds.maxY - selection.maxY)
            )
        case .horizontal, .vertical, .corner:
            var left = selection.minX, right = selection.maxX
            var bottom = selection.minY, top = selection.maxY
            if kind != .vertical {
                let minimum = min(12, selection.width)
                if start.x < selection.midX { left = min(max(left + dx, bounds.minX), right - minimum) }
                else { right = max(min(right + dx, bounds.maxX), left + minimum) }
            }
            if kind != .horizontal {
                let minimum = min(12, selection.height)
                if start.y < selection.midY { bottom = min(max(bottom + dy, bounds.minY), top - minimum) }
                else { top = max(min(top + dy, bounds.maxY), bottom + minimum) }
            }
            return CGRect(x: left, y: bottom, width: right - left, height: top - bottom)
        }
    }

    public func committed(at point: CGPoint, in bounds: CGRect) -> CGRect {
        let rect = rect(at: point, in: bounds)
        return rect.width >= 4 && rect.height >= 4 ? rect : selection
    }
}
