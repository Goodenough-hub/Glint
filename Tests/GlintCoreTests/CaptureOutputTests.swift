import AppKit
import Testing
@testable import GlintCore

struct CaptureOutputTests {
    @Test("Retina 裁剪按原屏幕坐标绘制标注，贴图位置包含副屏原点")
    func annotatedCrop() throws {
        let size = CGSize(width: 300, height: 240)
        let selection = CGRect(x: 100, y: 150, width: 120, height: 80)
        let target = try #require(CaptureTarget(displayID: 1, pointSize: size, selection: selection))
        #expect(target.frame(on: CGRect(x: -300, y: 10, width: 300, height: 240)) ==
                CGRect(x: -200, y: 160, width: 120, height: 80))
        let context = try #require(CGContext(data: nil, width: 600, height: 480, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 600, height: 480))
        let image = try #require(context.makeImage())
        var mark = Annotation(tool: .pen, start: CGPoint(x: 110, y: 219), color: .red, width: 4)
        mark.extend(to: CGPoint(x: 130, y: 219))
        let result = try #require(target.crop(image, marks: [mark]))
        #expect(result.width == 240 && result.height == 160)
        let rep = NSBitmapImageRep(cgImage: result)
        let top = try #require(rep.colorAt(x: 40, y: 22)?.usingColorSpace(.sRGB))
        let bottom = try #require(rep.colorAt(x: 40, y: 138)?.usingColorSpace(.sRGB))
        #expect(top.redComponent > 0.9 && top.greenComponent < 0.2)
        #expect(bottom.greenComponent > 0.9)
        let plain = try #require(target.crop(image))
        let original = try #require(NSBitmapImageRep(cgImage: plain).colorAt(x: 40, y: 22)?.usingColorSpace(.sRGB))
        #expect(original.greenComponent > 0.9)

        // 马赛克无法从源图取样时，不能静默输出未打码的截图。
        var invalid = Annotation(tool: .mosaic, start: CGPoint(x: 310, y: 150), color: .black, width: 4)
        invalid.extend(to: CGPoint(x: 350, y: 230))
        #expect(target.crop(image, marks: [invalid]) == nil)
    }
}
