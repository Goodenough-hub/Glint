import AppKit
import GlintCore

final class CaptureLoupe: NSView {
    private static let panelSize = CGSize(width: 156, height: 176)
    private let pointSize: CGSize
    private let sampler: CaptureColorSampler?
    private var sample: CaptureColorSampler.Sample?
    private var usesHex = false
    private var copyHint: Task<Void, Never>?

    var reading: String? { usesHex ? sample?.hex : sample?.rgb }

    init(image: CGImage, pointSize: CGSize) {
        self.pointSize = pointSize
        sampler = CaptureColorSampler(image: image, pointSize: pointSize)
        super.init(frame: CGRect(origin: .zero, size: Self.panelSize))
        isHidden = true
        wantsLayer = true
        layer?.masksToBounds = false
        layer?.shadowColor = NSColor(hex: 0x031825).cgColor
        layer?.shadowOpacity = 0.3
        layer?.shadowRadius = 14
        layer?.shadowOffset = CGSize(width: 0, height: -6)
        layer?.shadowPath = CGPath(roundedRect: bounds, cornerWidth: 12, cornerHeight: 12, transform: nil)
    }

    required init?(coder: NSCoder) { return nil }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// 坐标均相对 overlay 左下角；avoiding 最后一项是选区，前面是工具栏。
    func show(at point: CGPoint, avoiding: [CGRect]) {
        sample = sampler?.sample(at: point)
        guard sample != nil else {
            isHidden = true
            return
        }
        let area = superview?.bounds ?? CGRect(origin: .zero, size: pointSize)
        frame = CaptureGeometry.loupeFrame(at: point, in: area, size: Self.panelSize, avoiding: avoiding)
        if bounds.size != Self.panelSize { bounds.size = Self.panelSize }
        needsDisplay = true
        isHidden = false
    }

    func toggleFormat() {
        usesHex.toggle()
        needsDisplay = true
    }

    func didCopy() {
        copyHint?.cancel()
        copyHint = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
            guard !Task.isCancelled else { return }
            self?.copyHint = nil
            self?.needsDisplay = true
        }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let sample, let reading, let context = NSGraphicsContext.current?.cgContext else { return }
        let color = NSColor(srgbRed: CGFloat(sample.red) / 255, green: CGFloat(sample.green) / 255,
                            blue: CGFloat(sample.blue) / 255, alpha: 1)
        let panel = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 12, yRadius: 12)
        NSColor(hex: 0x10202D, alpha: 0.93).setFill()
        panel.fill()
        NSColor.white.withAlphaComponent(0.21).setStroke()
        panel.stroke()
        drawGrid(sample.preview, color: color, in: context)

        let coords = "\(sample.x), \(sample.y)" as NSString
        let positionStyle: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 10, weight: .regular), .foregroundColor: NSColor.white,
        ]
        let badge = CGRect(x: 11, y: 147, width: ceil(coords.size(withAttributes: positionStyle).width) + 10, height: 18)
        NSColor(hex: 0x132331, alpha: 0.75).setFill()
        NSBezierPath(roundedRect: badge, xRadius: 4, yRadius: 4).fill()
        coords.draw(at: CGPoint(x: 16, y: 150), withAttributes: positionStyle)

        let chip = NSBezierPath(roundedRect: CGRect(x: 10, y: 51, width: 14, height: 14), xRadius: 4, yRadius: 4)
        color.setFill()
        chip.fill()
        NSColor.white.withAlphaComponent(0.36).setStroke()
        chip.stroke()
        (reading as NSString).draw(at: CGPoint(x: 31, y: 51), withAttributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular), .foregroundColor: NSColor.white,
        ])
        let hintStyle: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 10.5), .foregroundColor: NSColor(hex: 0xD2DCE3),
        ]
        let copyText = copyHint == nil ? "C　复制颜色值" : "已复制"
        (copyText as NSString).draw(at: CGPoint(x: 10, y: 29), withAttributes: hintStyle)
        ("Shift　切换 RGB / HEX" as NSString).draw(at: CGPoint(x: 10, y: 11), withAttributes: hintStyle)
    }

    private func drawGrid(_ image: CGImage, color: NSColor, in context: CGContext) {
        let viewport = CGRect(x: 5, y: 74, width: 146, height: 97)
        let cell: CGFloat = 8
        let width = CGFloat(image.width) * cell
        let height = CGFloat(image.height) * cell
        let grid = CGRect(x: viewport.midX - width / 2, y: viewport.midY - height / 2, width: width, height: height)
        let center = CGRect(x: grid.midX - cell / 2, y: grid.midY - cell / 2, width: cell, height: cell)

        context.saveGState()
        defer { context.restoreGState() }
        NSBezierPath(roundedRect: viewport, xRadius: 8, yRadius: 8).addClip()
        NSColor(hex: 0x1E2A36).setFill()
        context.fill(viewport)
        context.interpolationQuality = .none
        context.draw(image, in: grid)
        NSColor(hex: 0x062030, alpha: 0.15).setStroke()
        context.setLineWidth(0.5)
        for x in stride(from: grid.minX + cell, to: grid.maxX, by: cell) {
            context.move(to: CGPoint(x: x, y: grid.minY))
            context.addLine(to: CGPoint(x: x, y: grid.maxY))
        }
        for y in stride(from: grid.minY + cell, to: grid.maxY, by: cell) {
            context.move(to: CGPoint(x: grid.minX, y: y))
            context.addLine(to: CGPoint(x: grid.maxX, y: y))
        }
        context.strokePath()
        NSColor(hex: 0x007DFF, alpha: 0.4).setFill()
        context.fill(CGRect(x: grid.minX, y: center.minY, width: width, height: cell))
        context.fill(CGRect(x: center.minX, y: grid.minY, width: cell, height: height))
        color.setFill()
        context.fill(center)
        NSColor.white.setStroke()
        context.stroke(center, width: 2.5)
        NSColor(hex: 0x0068D9).setStroke()
        context.stroke(center, width: 1.5)
    }
}
