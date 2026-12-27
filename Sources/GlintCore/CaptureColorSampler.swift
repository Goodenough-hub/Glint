import CoreGraphics
import Foundation

/// 原图始终不变；每次只把光标附近的像素转换到同一个 sRGB 小画布。
public final class CaptureColorSampler {
    public struct Sample {
        public let x: Int
        public let y: Int
        public let red: Int
        public let green: Int
        public let blue: Int
        public let preview: CGImage

        public var rgb: String { "\(red), \(green), \(blue)" }
        public var hex: String { String(format: "#%02X%02X%02X", red, green, blue) }
    }

    private static let columns = 19
    private static let rows = 13
    private let image: CGImage
    private let pointSize: CGSize
    private let bitmap: CGContext

    public init?(image: CGImage, pointSize: CGSize) {
        let format = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        guard pointSize.width.isFinite, pointSize.height.isFinite, pointSize.width > 0, pointSize.height > 0,
              image.width > 0, image.height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let bitmap = CGContext(data: nil, width: Self.columns, height: Self.rows, bitsPerComponent: 8,
                                     bytesPerRow: 0, space: space, bitmapInfo: format) else { return nil }
        bitmap.interpolationQuality = .none
        bitmap.setBlendMode(.copy)
        self.image = image
        self.pointSize = pointSize
        self.bitmap = bitmap
    }

    /// 输入为屏幕左下原点的局部点，返回原图左上原点的零基像素坐标。
    public func sample(at point: CGPoint) -> Sample? {
        guard point.x.isFinite, point.y.isFinite else { return nil }
        let u = min(max(point.x, 0), pointSize.width) / pointSize.width
        let v = (pointSize.height - min(max(point.y, 0), pointSize.height)) / pointSize.height
        let x = min(image.width - 1, Int((u * CGFloat(image.width)).rounded()))
        let y = min(image.height - 1, Int((v * CGFloat(image.height)).rounded()))
        let window = CGRect(x: x - Self.columns / 2, y: y - Self.rows / 2, width: Self.columns, height: Self.rows)
        let region = window.intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let tile = image.cropping(to: region) else { return nil }

        // CGImage 从上往下裁剪，CGContext 从下往上画。边缘补透明像素，中心始终对准采样点。
        if region != window { bitmap.clear(CGRect(origin: .zero, size: window.size)) }
        bitmap.draw(tile, in: CGRect(x: region.minX - window.minX, y: window.maxY - region.maxY,
                                    width: region.width, height: region.height))
        guard let data = bitmap.data, let preview = bitmap.makeImage() else { return nil }
        let offset = (Self.rows / 2) * bitmap.bytesPerRow + (Self.columns / 2) * 4
        let rgba = data.assumingMemoryBound(to: UInt8.self).advanced(by: offset)
        let alpha = Int(rgba[3])
        func channel(_ index: Int) -> Int {
            alpha == 0 ? 0 : min(255, (Int(rgba[index]) * 255 + alpha / 2) / alpha)
        }
        return Sample(x: x, y: y, red: channel(0), green: channel(1), blue: channel(2), preview: preview)
    }
}
