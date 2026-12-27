import Foundation

public struct PinPreferences: Codable, Equatable, Sendable {
    public enum Scale: Int, CaseIterable, Codable, Sendable {
        case half = 50, threeQuarters = 75, original = 100, enlarged = 125
    }

    public enum DoubleClick: String, CaseIterable, Codable, Sendable {
        case close, originalSize, hide, halfOpacity
    }

    public var opacity = 95.0
    public var scale = Scale.threeQuarters
    public var showBorder = true
    public var showShadow = true
    public var doubleClick = DoubleClick.close

    public init() {}
}

// 只保存单张贴图的临时操作，不把手动缩放或双击状态写入偏好设置。
public struct PinPresentation: Equatable, Sendable {
    public private(set) var activeAction: PinPreferences.DoubleClick?
    private var manualSize: CGSize?

    public init() {}

    /// 选区已经是全局 AppKit 点坐标；只有剪贴板图片才套用默认缩放、居中和错位。
    public mutating func initialFrame(at frame: CGRect?, preferences: PinPreferences, original: CGSize,
                                      visibleFrame: CGRect, cascadeIndex: Int) -> CGRect {
        if let frame {
            setManualSize(frame.size)
            return frame
        }
        let size = size(for: preferences, original: original, screen: visibleFrame.size)
        let offset = CGFloat(cascadeIndex % 5) * 24
        return CGRect(x: visibleFrame.midX - size.width / 2 + offset,
                      y: visibleFrame.midY - size.height / 2 - offset,
                      width: size.width, height: size.height)
    }

    public static func zoomedFrame(_ frame: CGRect, by factor: CGFloat, around anchor: CGPoint,
                                   originalWidth: CGFloat, visibleFrame: CGRect) -> CGRect {
        let area = visibleFrame.insetBy(dx: 14, dy: 14)
        guard !frame.isEmpty, !area.isEmpty else { return frame }
        let maxWidth = min(area.width, area.height * frame.width / frame.height)
        let width = min(maxWidth, max(frame.width * factor, min(36, originalWidth)))
        guard width != frame.width else { return frame }
        let scale = width / frame.width
        let height = frame.height * scale
        let x = anchor.x - (anchor.x - frame.minX) * scale
        let y = anchor.y - (anchor.y - frame.minY) * scale
        return CGRect(x: max(area.minX, min(x, area.maxX - width)),
                      y: max(area.minY, min(y, area.maxY - height)),
                      width: width, height: height)
    }

    public mutating func doubleClick(_ action: PinPreferences.DoubleClick) {
        activeAction = activeAction == action ? nil : action
    }

    public mutating func setManualSize(_ size: CGSize) {
        if activeAction == .originalSize { activeAction = nil }
        manualSize = size
    }

    public mutating func update(from old: PinPreferences, to new: PinPreferences) {
        if old.scale != new.scale { manualSize = nil }
        activeAction = nil
    }

    public func opacity(for preferences: PinPreferences) -> Double {
        activeAction == .halfOpacity ? 0.5 : min(100, max(20, preferences.opacity)) / 100
    }

    public func size(for preferences: PinPreferences, original: CGSize, screen: CGSize? = nil) -> CGSize {
        if activeAction == .originalSize { return original }
        if let manualSize { return manualSize }
        var scale = CGFloat(preferences.scale.rawValue) / 100
        if let screen {
            scale = min(scale, screen.width * 0.8 / original.width, screen.height * 0.8 / original.height)
        }
        return CGSize(width: max(60, original.width * scale), height: max(30, original.height * scale))
    }
}
