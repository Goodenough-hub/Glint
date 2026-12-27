import AppKit
import Testing
import GlintCore

@Suite struct AnnotationRendererTests {
    private let size = CGSize(width: 80, height: 80)

    private func bitmap(scale: Int = 1) throws -> CGContext {
        let format = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        let context = try #require(CGContext(
            data: nil, width: 80 * scale, height: 80 * scale, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: format
        ))
        context.clear(CGRect(x: 0, y: 0, width: context.width, height: context.height))
        return context
    }

    // 测试取样也用左下角原点；位图内存的第一行在最上方。
    private func pixel(_ context: CGContext, _ x: Int, _ y: Int) -> (red: UInt8, green: UInt8, blue: UInt8, alpha: UInt8) {
        let offset = (context.height - 1 - y) * context.bytesPerRow + x * 4
        let bytes = context.data!.assumingMemoryBound(to: UInt8.self)
        return (bytes[offset], bytes[offset + 1], bytes[offset + 2], bytes[offset + 3])
    }

    @Test func drawsOnlyMarksWithDraftOnTopAndRespectsCallerMapping() throws {
        let context = try bitmap(scale: 2)
        let source = try #require(context.makeImage())
        context.scaleBy(x: 2, y: 2)
        context.translateBy(x: -10, y: -5)
        context.clip(to: CGRect(x: 20, y: 10, width: 40, height: 60))
        var box = Annotation(tool: .rect, start: CGPoint(x: 70, y: 60), color: .red, width: 4)
        box.extend(to: CGPoint(x: 12, y: 20))
        var draft = Annotation(tool: .pen, start: CGPoint(x: 40, y: 50), color: .blue, width: 4)
        draft.extend(to: CGPoint(x: 40, y: 65))
        AnnotationRenderer.draw([box], draft: draft, in: context, source: source, pointSize: size)

        #expect(pixel(context, 40, 110).red > 200)
        #expect(pixel(context, 60, 110).blue > 200)
        #expect(pixel(context, 10, 110).alpha == 0)
        #expect(pixel(context, 40, 70).alpha == 0)
    }

    @Test func arrowPointsAtEndAndHighlightHasSquareTranslucentCaps() throws {
        let context = try bitmap()
        let source = try #require(context.makeImage())
        var arrow = Annotation(tool: .arrow, start: CGPoint(x: 40, y: 10), color: .red, width: 5)
        arrow.extend(to: CGPoint(x: 40, y: 76))
        var marker = Annotation(tool: .highlight, start: CGPoint(x: 12, y: 20), color: .yellow, width: 2)
        marker.extend(to: CGPoint(x: 68, y: 20))
        AnnotationRenderer.draw([marker, arrow], draft: nil, in: context, source: source, pointSize: size)

        #expect(pixel(context, 48, 51).alpha > 200)
        #expect(pixel(context, 48, 35).alpha == 0)
        #expect(pixel(context, 40, 35).alpha == 255)
        #expect((120...125).contains(Int(pixel(context, 7, 24).alpha)))
        #expect(pixel(context, 6, 24).alpha == 0)
    }

    @Test func textExtendsRightAndDownFromItsTopLeftCorner() throws {
        let context = try bitmap()
        let source = try #require(context.makeImage())
        var text = Annotation(tool: .text, start: CGPoint(x: 15, y: 65), color: .red, width: 4)
        text.text = "F"
        AnnotationRenderer.draw([], draft: text, in: context, source: source, pointSize: size)

        var ink = CGRect.null
        for y in 0..<80 {
            for x in 0..<80 where pixel(context, x, y).alpha > 0 {
                ink = ink.union(CGRect(x: x, y: y, width: 1, height: 1))
            }
        }
        #expect(!ink.isNull)
        #expect(ink.minX >= 15 && ink.minX < 20)
        #expect(ink.maxY <= 65 && ink.maxY > 55)
        #expect(ink.minY > 37 && ink.minY < 50)
    }

    @Test func mosaicSamplesTopOfRetinaSourceAndClipsReverseDragToScreen() throws {
        let original = try bitmap(scale: 2)
        original.setFillColor(NSColor.blue.cgColor)
        original.fill(CGRect(x: 0, y: 0, width: 160, height: 160))
        original.setFillColor(NSColor.red.cgColor)
        original.fill(CGRect(x: 32, y: 128, width: 128, height: 32))
        original.setFillColor(NSColor.green.cgColor)
        original.fill(CGRect(x: 32, y: 96, width: 128, height: 32))
        original.setFillColor(NSColor.white.cgColor)
        original.fill(CGRect(x: 34, y: 128, width: 4, height: 32))
        let source = try #require(original.makeImage())
        let context = try bitmap()
        var mosaic = Annotation(tool: .mosaic, start: CGPoint(x: 96, y: 85), color: .black, width: 4)
        mosaic.extend(to: CGPoint(x: 16, y: 48))
        AnnotationRenderer.draw([mosaic], draft: nil, in: context, source: source, pointSize: size)

        // 原图的白色细条和相邻红色区域应合并为一个色块。
        #expect(pixel(context, 17, 72).green == pixel(context, 28, 72).green)
        #expect(pixel(context, 17, 72).red > 200)
        #expect(pixel(context, 79, 79).red > 200)
        #expect(pixel(context, 79, 48).green > 200)
        #expect(pixel(context, 15, 72).alpha == 0)
        #expect(pixel(context, 50, 47).alpha == 0)
        #expect(pixel(context, 50, 8).alpha == 0)
    }
}
