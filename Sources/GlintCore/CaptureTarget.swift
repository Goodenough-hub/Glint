import Foundation
import CoreGraphics

/// 只保存屏幕局部坐标；屏幕重新排列后也不改截其他显示器。
public struct CaptureTarget: Sendable {
    public let displayID: UInt32
    private let pointSize: CGSize
    private let selection: CGRect

    public init?(displayID: UInt32, pointSize: CGSize, selection: CGRect) {
        guard !selection.isEmpty, CGRect(origin: .zero, size: pointSize).contains(selection) else { return nil }
        self.displayID = displayID
        self.pointSize = pointSize
        self.selection = selection
    }

    public var sourceRect: CGRect {
        CGRect(x: selection.minX, y: pointSize.height - selection.maxY, width: selection.width, height: selection.height)
    }

    public func matches(displayID: UInt32?, pointSize: CGSize) -> Bool {
        self.displayID == displayID && self.pointSize == pointSize
    }

    public func pixels(in size: CGSize) -> CGRect? {
        CaptureGeometry.pixelRect(selection: selection, pointSize: pointSize, pixelSize: size)?.cgRect
    }

    public func frame(on screen: CGRect) -> CGRect {
        selection.offsetBy(dx: screen.minX, dy: screen.minY)
    }

    public func crop(_ image: CGImage, marks: [Annotation] = []) -> CGImage? {
        let size = CGSize(width: image.width, height: image.height)
        guard let rect = pixels(in: size), let cropped = image.cropping(to: rect) else { return nil }
        // 单独分配选区位图，避免贴图持续持有整个屏幕的像素。
        guard let context = CGContext(data: nil, width: cropped.width, height: cropped.height,
            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.draw(cropped, in: CGRect(origin: .zero, size: rect.size))
        if !marks.isEmpty {
            // 裁剪框原点在左上，画布和标注的原点在左下。平移量使用取整后的实际像素。
            context.translateBy(x: -rect.minX, y: rect.maxY - size.height)
            context.scaleBy(x: size.width / pointSize.width, y: size.height / pointSize.height)
            // 马赛克等标注未画成功时，不能把原图当成编辑结果交付。
            guard AnnotationRenderer.draw(marks, draft: nil, in: context, source: image, pointSize: pointSize) else { return nil }
        }
        return context.makeImage()
    }
}

public enum CaptureCountdown {
    @MainActor public static func run(
        seconds: Int, tick: (Int) -> Void,
        wait: () async throws -> Void = { try await Task.sleep(for: .seconds(1)) }
    ) async throws {
        for remaining in stride(from: seconds, to: 0, by: -1) {
            try Task.checkCancellation()
            tick(remaining)
            try await wait()
        }
        try Task.checkCancellation()
    }
}
