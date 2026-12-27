import AppKit
import CoreText

public enum AnnotationRenderer {
    /// 调用方已绘制底图并设置裁剪和坐标变换。source 和 pointSize 对应整张屏幕。
    @discardableResult
    public static func draw(
        _ marks: [Annotation], draft: Annotation?, in context: CGContext,
        source: CGImage, pointSize: CGSize
    ) -> Bool {
        for mark in marks {
            guard paint(mark, in: context, source: source, pointSize: pointSize) else { return false }
        }
        guard let draft else { return true }
        return paint(draft, in: context, source: source, pointSize: pointSize)
    }

    /// 复用实际笔迹，在落点周围检测 11 × 11 点。没有命中时位图仍为空，可继续检测下一层。
    static func topmostIndex(at point: CGPoint, in marks: [Annotation]) -> Int? {
        let side = 11
        guard !marks.isEmpty, let probe = CGContext(
            data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let data = probe.data else { return nil }
        probe.clear(CGRect(x: 0, y: 0, width: side, height: side))
        let pixels = UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt32.self), count: side * side)
        let center = CGFloat(side) / 2
        probe.translateBy(x: center - point.x, y: center - point.y)
        for index in marks.indices.reversed() {
            guard paint(marks[index], in: probe, source: nil, pointSize: .zero) else { continue }
            if pixels.contains(where: { $0 != 0 }) { return index }
        }
        return nil
    }

    private static func paint(
        _ mark: Annotation, in context: CGContext, source: CGImage?, pointSize: CGSize
    ) -> Bool {
        guard mark.width > 0, mark.width.isFinite else { return false }
        context.saveGState()
        defer { context.restoreGState() }
        if mark.tool == .mosaic {
            if let source {
                return drawMosaic(mark, in: context, source: source, pointSize: pointSize)
            } else {
                // 命中测试只需检测覆盖区域，不采样原图。
                context.fill(mark.bounds)
            }
            return true
        }

        let color = mark.color.cgColor
        context.setStrokeColor(color)
        context.setFillColor(color)
        context.setLineWidth(mark.width)
        context.setLineJoin(.round)
        context.setLineCap(.round)
        switch mark.tool {
        case .rect:
            context.beginPath()
            context.addRect(mark.bounds)
            context.strokePath()
        case .ellipse:
            context.strokeEllipse(in: mark.bounds)
        case .arrow:
            drawArrow(mark, in: context)
        case .pen, .highlight:
            if mark.tool == .highlight {
                context.setAlpha(0.48)
                context.setLineWidth(mark.width * 5)
                context.setLineCap(.square)
            }
            context.beginPath()
            context.addLines(between: mark.path)
            context.strokePath()
        case .text:
            let font = NSFont.systemFont(ofSize: 14 + mark.width * 2, weight: .semibold)
            let string = NSAttributedString(string: mark.text, attributes: [
                .font: font, NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true
            ])
            let line = CTLineCreateWithAttributedString(string)
            // CGContext 的文字矩阵不随图形状态恢复。Core Text 在非翻转坐标系中按基线绘制。
            let matrix = context.textMatrix
            context.textMatrix = .identity
            context.textPosition = CGPoint(x: mark.start.x, y: mark.start.y - font.ascender)
            CTLineDraw(line, context)
            context.textMatrix = matrix
        case .move, .erase, .mosaic:
            break
        }
        return true
    }

    private static func drawArrow(_ mark: Annotation, in context: CGContext) {
        let dx = mark.end.x - mark.start.x
        let dy = mark.end.y - mark.start.y
        let length = hypot(dx, dy)
        guard length > 0 else { return }
        let head = min(mark.width * 5.6, length * 0.55)
        context.translateBy(x: mark.end.x, y: mark.end.y)
        context.rotate(by: atan2(dy, dx))
        context.beginPath()
        context.move(to: CGPoint(x: -length, y: 0))
        context.addLine(to: CGPoint(x: -head * 0.72, y: 0))
        context.strokePath()
        context.move(to: .zero)
        context.addLine(to: CGPoint(x: -head, y: -head * 0.41))
        context.addLine(to: CGPoint(x: -head * 0.75, y: 0))
        context.addLine(to: CGPoint(x: -head, y: head * 0.41))
        context.closePath()
        context.drawPath(using: .fillStroke)
    }

    private static func drawMosaic(
        _ mark: Annotation, in context: CGContext, source: CGImage, pointSize: CGSize
    ) -> Bool {
        let rect = mark.bounds.intersection(CGRect(origin: .zero, size: pointSize))
        guard let pixels = CaptureGeometry.pixelRect(
            selection: rect, pointSize: pointSize,
            pixelSize: CGSize(width: source.width, height: source.height)
        ), let crop = source.cropping(to: pixels.cgRect) else { return false }

        // 在屏幕点坐标中确定格数，预览与导出使用同样的像素块。
        let block = mark.width * 4
        let columns = max(1, Int(min(CGFloat(crop.width), (rect.width / block).rounded())))
        let rows = max(1, Int(min(CGFloat(crop.height), (rect.height / block).rounded())))
        guard let small = CGContext(
            data: nil, width: columns, height: rows, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return false }
        small.interpolationQuality = .high
        small.draw(crop, in: CGRect(x: 0, y: 0, width: columns, height: rows))
        guard let image = small.makeImage() else { return false }
        context.interpolationQuality = .none
        context.draw(image, in: rect)
        return true
    }
}
