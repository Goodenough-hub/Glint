import CoreGraphics

extension CaptureGeometry {
    /// avoiding 依次为工具栏、可选的二级工具栏、选区；无选区时末项用 .zero。
    public static func loupeFrame(at point: CGPoint, in bounds: CGRect, size: CGSize, avoiding: [CGRect]) -> CGRect {
        guard !bounds.isEmpty, size.width > 0, size.height > 0 else { return .zero }
        let margin = min(5, bounds.width / 4, bounds.height / 4)
        let room = bounds.insetBy(dx: margin, dy: margin)
        let scale = min(1, room.width / size.width, room.height / size.height)
        let width = size.width * scale
        let height = size.height * scale
        let right = point.x + 24
        let left = point.x - width - 24
        let below = point.y - height - 22
        let above = point.y + 22
        let preferred = CGRect(x: right + width <= room.maxX ? right : left,
                               y: below >= room.minY ? below : above, width: width, height: height)
        if room.contains(preferred), !avoiding.contains(where: { $0.intersects(preferred) }) { return preferred }

        // 在光标四周和障碍物边缘选位置，避免只试四个象限时漏掉栏边的空隙。
        var xs = [right, left, point.x - width / 2, room.minX, room.maxX - width]
        var ys = [below, above, point.y - height / 2, room.minY, room.maxY - height]
        for rect in avoiding where !rect.isEmpty {
            xs.append(rect.maxX + 5)
            xs.append(rect.minX - width - 5)
            ys.append(rect.maxY + 5)
            ys.append(rect.minY - height - 5)
        }
        let cursor = CGRect(x: point.x - 12, y: point.y - 12, width: 24, height: 24)
        let toolbars = avoiding.dropLast()
        let selection = avoiding.last ?? .zero
        var best = preferred
        var bestScore = (CGFloat.infinity, CGFloat.infinity, CGFloat.infinity, CGFloat.infinity)
        for x in xs {
            for y in ys {
                let frame = CGRect(x: min(max(x, room.minX), room.maxX - width),
                                   y: min(max(y, room.minY), room.maxY - height), width: width, height: height)
                func overlap(_ rect: CGRect) -> CGFloat {
                    let part = frame.intersection(rect)
                    return part.isNull ? 0 : part.width * part.height
                }
                let bars = toolbars.reduce(CGFloat.zero) { $0 + overlap($1) }
                let distance = abs(frame.midX - point.x) + abs(frame.midY - point.y)
                let score = (overlap(cursor), bars, overlap(selection), distance)
                if score < bestScore {
                    best = frame
                    bestScore = score
                }
            }
        }
        return best
    }
}
