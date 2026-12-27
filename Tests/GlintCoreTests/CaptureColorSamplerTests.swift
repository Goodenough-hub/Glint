import CoreGraphics
import Foundation
import Testing
@testable import GlintCore

struct CaptureColorSamplerTests {
    // 与屏幕截图一样使用 BGRA；每行额外留 4 字节，防止把行跨度误当作像素宽度。
    private func image() throws -> CGImage {
        var bytes = Data()
        for y in 0..<3 {
            for x in 0..<4 {
                bytes.append(contentsOf: [UInt8(240 + x), UInt8(10 + y), UInt8(x + 4 * y), 255])
            }
            bytes.append(contentsOf: [0, 0, 0, 0])
        }
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let provider = try #require(CGDataProvider(data: bytes as CFData))
        let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        return try #require(CGImage(width: 4, height: 3, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: 20, space: space, bitmapInfo: CGBitmapInfo(rawValue: info), provider: provider,
            decode: nil, shouldInterpolate: false, intent: .defaultIntent))
    }

    @Test("按横纵缩放独立换算左上角原图坐标，RGB 与 HEX 取自同一像素")
    func color() throws {
        let source = try image()
        let sampler = try #require(CaptureColorSampler(image: source, pointSize: CGSize(width: 2, height: 3)))
        let sample = try #require(sampler.sample(at: CGPoint(x: 0.8, y: 2)))
        #expect(sample.x == 2 && sample.y == 1)
        #expect(sample.rgb == "6, 11, 242")
        #expect(sample.hex == "#060BF2")
    }

    @Test("四角和越界点只读最外层像素，网格中心不随裁剪偏移")
    func edges() throws {
        let source = try image()
        let sampler = try #require(CaptureColorSampler(image: source, pointSize: CGSize(width: 2, height: 1.5)))
        for (point, x, y, hex) in [
            (CGPoint(x: 0, y: 1.5), 0, 0, "#000AF0"),
            (CGPoint(x: 2, y: 1.5), 3, 0, "#030AF3"),
            (CGPoint(x: -3, y: -4), 0, 2, "#080CF0"),
            (CGPoint(x: 2, y: 0), 3, 2, "#0B0CF3"),
            (CGPoint(x: 10, y: 8), 3, 0, "#030AF3"),
        ] {
            let sample = try #require(sampler.sample(at: point))
            #expect(sample.x == x && sample.y == y)
            #expect(sample.hex == hex)
            #expect(sample.preview.width == 19 && sample.preview.height == 13)
        }
    }

    @Test("边缘外的网格留空，重复采样不残留上一次的像素")
    func preview() throws {
        let source = try image()
        let sampler = try #require(CaptureColorSampler(image: source, pointSize: CGSize(width: 4, height: 3)))
        _ = sampler.sample(at: CGPoint(x: 3, y: 0))
        let sample = try #require(sampler.sample(at: CGPoint(x: 0, y: 3)))
        let data = try #require(sample.preview.dataProvider?.data)
        let stride = sample.preview.bytesPerRow
        let bytes = data as Data
        let center = 6 * stride + 9 * 4
        #expect(bytes[center + 3] == 255)
        #expect(bytes[center - 4 + 3] == 0)
        #expect(bytes[center - stride + 3] == 0)
        #expect(bytes[center + stride] == 4)
        #expect(bytes[center + 4] == 1)
    }

    @Test("无效尺寸或非有限坐标不读像素")
    func invalidInput() throws {
        let source = try image()
        #expect(CaptureColorSampler(image: source, pointSize: .zero) == nil)
        let sampler = try #require(CaptureColorSampler(image: source, pointSize: CGSize(width: 4, height: 3)))
        #expect(sampler.sample(at: CGPoint(x: CGFloat.nan, y: 0)) == nil)
    }

    @Test("光标在四角或容器比放大镜小时，面板仍在容器内")
    func placement() {
        let size = CGSize(width: 156, height: 176)
        for bounds in [CGRect(x: 0, y: 0, width: 720, height: 480), CGRect(x: 10, y: 20, width: 100, height: 80)] {
            for x in [bounds.minX, bounds.maxX] {
                for y in [bounds.minY, bounds.maxY] {
                    let point = CGPoint(x: x, y: y)
                    let frame = CaptureGeometry.loupeFrame(at: point, in: bounds, size: size, avoiding: [])
                    #expect(bounds.contains(frame))
                    #expect(!frame.contains(point))
                }
            }
        }
    }

    @Test("能避开选区时避开；空间不足时优先保留工具栏和光标")
    func avoidance() {
        let bounds = CGRect(x: 0, y: 0, width: 800, height: 600)
        let point = CGPoint(x: 400, y: 300)
        let size = CGSize(width: 156, height: 176)
        let toolbar = CGRect(x: 400, y: 0, width: 400, height: 600)
        let lower = CGRect(x: 0, y: 0, width: 800, height: 300)
        let left = CGRect(x: 0, y: 0, width: 400, height: 600)
        for selection in [lower, left] {
            let frame = CaptureGeometry.loupeFrame(at: point, in: bounds, size: size, avoiding: [toolbar, selection])
            #expect(!frame.intersects(toolbar))
            #expect(!frame.contains(point))
            if selection == lower { #expect(!frame.intersects(selection)) }
        }
    }
}
