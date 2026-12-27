import Foundation
import CoreGraphics

public struct WindowHitMap: Sendable {
    public struct Window: Equatable, Sendable {
        public let id: CGWindowID
        public let frame: CGRect
    }

    private let frontToBack: [Window]
    public var isEmpty: Bool { frontToBack.isEmpty }

    /// 保留 WindowServer 的前后顺序。所有屏幕共用主屏左上角作为 Quartz 原点。
    public init(windows: [[String: Any]], excludingPID: pid_t, primaryScreenTop: CGFloat) {
        frontToBack = windows.compactMap { info in
            guard let id = info[kCGWindowNumber as String] as? CGWindowID, id != kCGNullWindowID,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid != excludingPID,
                  info[kCGWindowLayer as String] as? Int == 0,
                  info[kCGWindowIsOnscreen as String] as? Bool == true,
                  let alpha = info[kCGWindowAlpha as String] as? Double, alpha > 0,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  rect.width >= 24, rect.height >= 24 else { return nil }
            let frame = CGRect(x: rect.minX, y: primaryScreenTop - rect.maxY, width: rect.width, height: rect.height)
            return Window(id: id, frame: frame)
        }
    }

    /// 输入与返回值均为 AppKit 全局点坐标，边界按 Quartz 的左闭右开、上闭下开处理。
    public func hit(at point: CGPoint) -> Window? {
        frontToBack.first { window in
            let frame = window.frame
            return point.x >= frame.minX && point.x < frame.maxX && point.y > frame.minY && point.y <= frame.maxY
        }
    }
}
