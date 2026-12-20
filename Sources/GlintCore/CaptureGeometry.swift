import Foundation
import CoreGraphics

public struct PixelRect: Equatable, Sendable {
    public let x: Int
    public let y: Int
    public let width: Int
    public let height: Int

    public init(x: Int, y: Int, width: Int, height: Int) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var cgRect: CGRect {
        CGRect(x: x, y: y, width: width, height: height)
    }
}

public struct PanelPlacement: Equatable, Sendable {
    public let frame: CGRect
    public let tailX: CGFloat
}

public enum CaptureGeometry {
    /// 把屏幕局部坐标（点，原点左下）换成 CGImage 像素坐标（原点左上）。
    public static func pixelRect(
        selection: CGRect,
        pointSize: CGSize,
        pixelSize: CGSize
    ) -> PixelRect? {
        guard pointSize.width > 0, pointSize.height > 0,
              pixelSize.width >= 1, pixelSize.height >= 1 else { return nil }
        let bounds = CGRect(origin: .zero, size: pointSize)
        let rect = selection.standardized.intersection(bounds)
        guard !rect.isNull, rect.width >= 1, rect.height >= 1 else { return nil }

        let scaleX = Double(pixelSize.width) / Double(pointSize.width)
        let scaleY = Double(pixelSize.height) / Double(pointSize.height)
        let left = Int((Double(rect.minX) * scaleX).rounded())
        let right = Int((Double(rect.maxX) * scaleX).rounded())
        let top = Int(((Double(pointSize.height) - Double(rect.maxY)) * scaleY).rounded())
        let bottom = Int(((Double(pointSize.height) - Double(rect.minY)) * scaleY).rounded())

        let x = max(0, min(Int(pixelSize.width) - 1, left))
        let y = max(0, min(Int(pixelSize.height) - 1, top))
        let width = min(Int(pixelSize.width) - x, max(0, right - left))
        let height = min(Int(pixelSize.height) - y, max(0, bottom - top))
        guard width > 0, height > 0 else { return nil }
        return PixelRect(x: x, y: y, width: width, height: height)
    }

    public static func panelPlacement(
        panelSize: CGSize,
        anchor: CGRect,
        visibleFrame: CGRect,
        gap: CGFloat = 10,
        margin: CGFloat = 8
    ) -> PanelPlacement {
        let width = min(panelSize.width, max(0, visibleFrame.width - margin * 2))
        let height = min(panelSize.height, max(0, visibleFrame.height - margin * 2))
        let preferredX = anchor.midX - width / 2
        let maxX = visibleFrame.maxX - width - margin
        let x = min(max(preferredX, visibleFrame.minX + margin), max(margin, maxX))

        let anchorBottom = min(anchor.minY, visibleFrame.maxY)
        let below = anchorBottom - gap - height
        let above = anchor.maxY + gap
        let y: CGFloat
        if below >= visibleFrame.minY + margin {
            y = below
        } else if above + height <= visibleFrame.maxY - margin {
            y = above
        } else {
            y = min(max(below, visibleFrame.minY + margin), max(visibleFrame.minY + margin, visibleFrame.maxY - height - margin))
        }

        let tail = min(max(anchor.midX - x, 20), max(20, width - 20))
        return PanelPlacement(
            frame: CGRect(x: x, y: y, width: width, height: height),
            tailX: tail
        )
    }
}
