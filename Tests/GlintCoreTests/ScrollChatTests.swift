import CoreGraphics
import CoreText
import Foundation
import Testing
@testable import GlintCore

@Suite(.serialized) struct ScrollChatTests {
    private let width = 768, height = 880

    // 坐标相对文档顶部，只有底部的跳转按钮固定在视口上。正文用真实字形，保留行间空白。
    private enum Content { case chat, repeated, sections }

    private func chat(_ offset: Int = 0, extra: Int = 0, actions: [CGPoint] = [],
                      floating: Bool = false, redraw: Bool = false, content: Content = .chat) throws -> CGImage {
        let h = height + extra
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(CGContext(
            data: nil, width: width, height: h, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
            bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        ))
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: h))
        let font = CTFontCreateWithName("PingFangSC-Regular" as CFString, 20, nil)
        for i in 0..<48 {
            let number: Int
            switch content {
            case .chat: number = i
            case .repeated: number = 0
            case .sections: number = i % 19
            }
            let label = "第 \(number) 条回复，编号 \(number * 3719)，滚动时文字和消息一起移动。"
            let line = NSAttributedString(string: label, attributes: [.init(kCTFontAttributeName as String): font])
            let y = i * 48 + 24 + (redraw && i == 9 ? 1 : 0)
            context.textPosition = CGPoint(x: 60 + number * 17 % 61, y: h + offset - y)
            CTLineDraw(CTLineCreateWithAttributedString(line), context)
            if content == .sections, number.isMultiple(of: 2) {
                context.setFillColor(gray: 0.2, alpha: 1)
                for x in [100, 600] {
                    context.fill(CGRect(x: x, y: h + offset - y - 13, width: 10 + i / 19 * 5, height: 6))
                }
            }
        }
        context.setStrokeColor(gray: 0.4, alpha: 1)
        context.setLineWidth(2)
        for point in actions {
            for x in [0, 33, 66] {
                context.stroke(CGRect(x: point.x + CGFloat(x), y: CGFloat(h + offset) - point.y,
                                      width: 16, height: 16))
            }
        }
        if floating {
            context.setFillColor(gray: 0.88, alpha: 1)
            context.fillEllipse(in: CGRect(x: 358, y: 18, width: 52, height: 52))
        }
        return try #require(context.makeImage())
    }

    private let left = CGPoint(x: 60, y: 286)
    private let right = CGPoint(x: 600, y: 382)

    @Test("聊天正文向上翻，悬停按钮换边且底部有浮钮时能接上加速滚轮")
    func wheelTowardHistory() throws {
        let stitcher = ScrollStitcher(previewWidth: width, allowsUpward: true)
        let crop = 706 - height
        _ = try stitcher.append(chat(255, extra: crop, actions: [right], floating: true))
        for distance in [1, 3, 7, 26, 57, 106, 144, 174, 255] {
            let frame = try chat(255 - distance, extra: crop, actions: [left], floating: true)
            try #require(try stitcher.append(frame) == .prepended(height: 706 + distance), "位移 \(distance)")
        }
        let preview = try #require(stitcher.preview)
        let result = try stitcher.finish()
        #expect(CFEqual(preview.dataProvider?.data, result.dataProvider?.data))
    }

    @Test("悬停按钮换边后首步就能接上，预览和成图保留无按钮的原始行")
    func hoverSwitch() throws {
        let stitcher = ScrollStitcher(previewWidth: width)
        _ = try stitcher.append(chat(actions: [right]))
        for offset in [24, 27, 108] {
            try #require(try stitcher.append(chat(offset, actions: [left])) == .appended(height: height + offset))
            let expected = try chat(extra: offset)
            #expect(CFEqual(stitcher.preview?.dataProvider?.data, expected.dataProvider?.data))
        }
        let result = try stitcher.finish()
        #expect(CFEqual(result.dataProvider?.data, try chat(extra: 108).dataProvider?.data))
    }

    @Test("工具按钮反复跨过接缝时，后续露出的原文不会被半截图标盖住")
    func controlsAcrossSeam() throws {
        let stitcher = ScrollStitcher(previewWidth: width)
        for i in 0...3 {
            let point = CGPoint(x: i.isMultiple(of: 2) ? right.x : left.x, y: CGFloat(480 - 15 * i))
            let frame = try chat(24 * i, actions: i == 3 ? [] : [point])
            let update = try stitcher.append(frame)
            try #require(update == (i == 0 ? .started : .appended(height: height + 24 * i)))
        }
        let expected = try chat(extra: 72)
        #expect(CFEqual(stitcher.preview?.dataProvider?.data, expected.dataProvider?.data))
        #expect(CFEqual(try stitcher.finish().dataProvider?.data, expected.dataProvider?.data))
    }

    @Test("正文静止时分散的操作按钮和浮钮不报失配，也不改变基准")
    func controlsOnly() throws {
        let stitcher = ScrollStitcher(previewWidth: width)
        _ = try stitcher.append(chat())
        let first = stitcher.preview
        #expect(try stitcher.append(chat(actions: [left], floating: true)) == .unchanged)
        #expect(stitcher.preview === first)
        #expect(throws: ScrollStitcher.Failure.noMovement) { try stitcher.finish() }
        #expect(try stitcher.append(chat(32)) == .appended(height: height + 32))
    }

    @Test("悬停叠加底部浮钮或一行文字重绘时仍按整体位移追加")
    func localRedraw() throws {
        for redraw in [false, true] {
            let stitcher = ScrollStitcher()
            _ = try stitcher.append(chat(floating: !redraw))
            for offset in [2, 26, 106] {
                let frame = try chat(offset, actions: redraw ? [] : [left], floating: !redraw, redraw: redraw)
                try #require(try stitcher.append(frame) == .appended(height: height + offset))
            }
            #expect(try stitcher.finish().height == height + 106)
        }
    }

    @Test("重复消息和反向滚动不能靠分散按钮获得唯一位移，回到重叠区后能恢复")
    func protectsAnchor() throws {
        for content in [Content.repeated, .chat] {
            let stitcher = ScrollStitcher(previewWidth: width)
            _ = try stitcher.append(chat(96, actions: [right], content: content))
            let first = stitcher.preview
            let moved = try chat(content == .repeated ? 120 : 72, actions: [left], content: content)
            #expect(try stitcher.append(moved) == .unmatched)
            #expect(stitcher.preview === first)
            if content == .chat {
                #expect(try stitcher.append(chat(144, actions: [left])) == .appended(height: height + 48))
            }
        }
    }

    @Test("跨过整屏时，两列反复错位的标记不能被当成悬浮按钮")
    func differentSections() throws {
        let stitcher = ScrollStitcher(previewWidth: width)
        _ = try stitcher.append(chat(content: .sections))
        let first = stitcher.preview
        // 两组各 19 行，正文逐行相同，仅左右两列标记能区分组别。
        #expect(try stitcher.append(chat(19 * 48 + 24, content: .sections)) == .unmatched)
        #expect(stitcher.preview === first)
        #expect(try stitcher.append(chat(24, content: .sections)) == .appended(height: height + 24))
    }

    private func resampled(_ image: CGImage, shiftY: CGFloat, linear: Bool = false) throws -> CGImage {
        let w = image.width, h = image.height
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let bitmap = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        let ctx = try #require(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                                         bytesPerRow: w * 4, space: space, bitmapInfo: bitmap))
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        if !linear {
            ctx.interpolationQuality = .high
            ctx.draw(image, in: CGRect(x: 0, y: shiftY, width: CGFloat(w), height: CGFloat(h)))
            return try #require(ctx.makeImage())
        }
        let source = try #require(image.dataProvider?.data) as Data
        let base = Int(shiftY.rounded(.down))
        let alpha = Double(shiftY - CGFloat(base))
        func toLin(_ b: UInt8) -> Double {
            let c = Double(b) / 255.0
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        func toS(_ c: Double) -> UInt8 {
            let v = max(0, min(1, c))
            let s = v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1.0 / 2.4) - 0.055
            return UInt8(max(0, min(255, (s * 255.0).rounded())))
        }
        let dst = try #require(ctx.data).assumingMemoryBound(to: UInt8.self)
        source.withUnsafeBytes { raw in
            let src = raw.bindMemory(to: UInt8.self)
            for y in 0..<h {
                // CoreGraphics y=0 在底部，位图行 0 在顶部，所以shiftY>0对应源图向下取样。
                let i0 = y + base, i1 = i0 + 1
                guard i0 >= 0, i1 < h else { continue }
                for x in 0..<w {
                    let o0 = (i0 * w + x) * 4, o1 = (i1 * w + x) * 4, d = (y * w + x) * 4
                    for c in 0..<3 {
                        dst[d + c] = toS((1 - alpha) * toLin(src[o0 + c]) + alpha * toLin(src[o1 + c]))
                    }
                    dst[d + 3] = 255
                }
            }
        }
        return try #require(ctx.makeImage())
    }

    @Test("亚像素垂直重采样时（sRGB 与线性光）双向均能接上，且允许悬停与浮钮", arguments: [false, true])
    func subpixelResampling(linear: Bool) throws {
        let base = try chat(200, actions: [right], floating: true)
        for delta in [21.25, 21.35, 21.50, 114.30] as [CGFloat] {
            let moved = try resampled(chat(200, actions: [left], floating: true), shiftY: delta, linear: linear)
            let down = ScrollStitcher(previewWidth: width, allowsUpward: true)
            _ = try down.append(base)
            let resDown = try down.append(moved)
            let expected = Int(delta.rounded())
            if delta == 21.50 {
                guard case .appended(let h) = resDown else {
                    Issue.record("向下 21.50 未接上: \(resDown)"); return
                }
                #expect(h == height + 21 || h == height + 22)
            } else {
                #expect(resDown == .appended(height: height + expected), "linear=\(linear) delta=\(delta)")
            }

            let up = ScrollStitcher(previewWidth: width, allowsUpward: true)
            _ = try up.append(moved)
            let resUp = try up.append(base)
            if delta == 21.50 {
                guard case .prepended(let h) = resUp else {
                    Issue.record("向上 21.50 未接上: \(resUp)"); return
                }
                #expect(h == height + 21 || h == height + 22)
            } else {
                #expect(resUp == .prepended(height: height + expected), "linear=\(linear) delta=\(delta)")
            }
        }
    }

    @Test("亚像素回退不接受完全重复的列表或大面积错位页面")
    func subpixelRejectsAmbiguousAndWrong() throws {
        let repeatedBase = try chat(content: .repeated)
        let repeatedMoved = try resampled(repeatedBase, shiftY: 192.35)
        let s1 = ScrollStitcher(previewWidth: width, allowsUpward: true)
        _ = try s1.append(repeatedBase)
        let r1 = try s1.append(repeatedMoved)
        #expect(r1 == .unmatched)

        let s2 = ScrollStitcher(previewWidth: width, allowsUpward: true)
        _ = try s2.append(chat(content: .sections))
        let movedSections = try resampled(chat(19 * 48 + 24, content: .sections), shiftY: 0.35)
        let r2 = try s2.append(movedSections)
        #expect(r2 == .unmatched)
    }

    @Test("模拟 Chromium/Skia 亚像素重采样（gamma 1.8 偏差）双向均能接上，且容许悬停与浮钮")
    func subpixelSkiaRinging() throws {
        // 用 gamma 1.8 线性重采样近似 Orca 日志里的 mr≈4、r65=0、各分区相位一致分布。
        func gammaBlend(_ image: CGImage, shiftY: CGFloat) throws -> CGImage {
            let w = image.width, h = image.height
            let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
            let bitmap = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
            let ctx = try #require(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                                             bytesPerRow: w * 4, space: space, bitmapInfo: bitmap))
            ctx.setFillColor(gray: 1, alpha: 1)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            let srcData = try #require(image.dataProvider?.data) as Data
            let base = Int(shiftY.rounded(.down))
            let t = Double(shiftY - CGFloat(base))
            let dst = try #require(ctx.data).assumingMemoryBound(to: UInt8.self)
            srcData.withUnsafeBytes { raw in
                let src = raw.bindMemory(to: UInt8.self)
                for y in 0..<h {
                    let i0 = y + base, i1 = i0 + 1
                    guard i0 >= 0, i1 < h else { continue }
                    for x in 0..<w {
                        let o0 = (i0 * w + x) * 4, o1 = (i1 * w + x) * 4, d = (y * w + x) * 4
                        for c in 0..<3 {
                            let v0 = pow(Double(src[o0 + c]) / 255.0, 1.8)
                            let v1 = pow(Double(src[o1 + c]) / 255.0, 1.8)
                            let out = pow(max(0, min(1, (1 - t) * v0 + t * v1)), 1.0 / 1.8) * 255.0
                            dst[d + c] = UInt8(max(0, min(255, out.rounded())))
                        }
                        dst[d + 3] = 255
                    }
                }
            }
            return try #require(ctx.makeImage())
        }

        let base = try chat(200, actions: [right], floating: true)
        for delta in [28.28, 351.28] as [CGFloat] {
            let moved = try gammaBlend(chat(200, actions: [left], floating: true), shiftY: delta)
            let expected = Int(delta.rounded())
            let down = ScrollStitcher(previewWidth: width, allowsUpward: true)
            _ = try down.append(base)
            #expect(try down.append(moved) == .appended(height: height + expected), "down \(delta)")
            let up = ScrollStitcher(previewWidth: width, allowsUpward: true)
            _ = try up.append(moved)
            #expect(try up.append(base) == .prepended(height: height + expected), "up \(delta)")
        }
    }

    @Test("近整数对齐但带轻微亚像素边缘平滑时（ph≈0.00–0.02）双向均能接上")
    func subpixelNearInteger() throws {
        // 模拟 Orca 日志中 shift=38/146/148/442/861 的情况：整数位移对齐后仍有边缘重采样（ph≈0.01）。
        func mildResample(_ image: CGImage, shiftY: Int, phase: Double, spread: Double) throws -> CGImage {
            let w = image.width, h = image.height
            let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
            let bitmap = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
            let ctx = try #require(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                                             bytesPerRow: w * 4, space: space, bitmapInfo: bitmap))
            ctx.setFillColor(gray: 1, alpha: 1)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            let srcData = try #require(image.dataProvider?.data) as Data
            let dst = try #require(ctx.data).assumingMemoryBound(to: UInt8.self)
            let wp = max(0, spread - phase * 0.5)
            let wn = max(0, spread + phase * 0.5)
            let w0 = 1.0 - wp - wn
            srcData.withUnsafeBytes { raw in
                let src = raw.bindMemory(to: UInt8.self)
                for y in 0..<h {
                    let i = y + shiftY
                    guard i >= 1, i + 1 < h else { continue }
                    for x in 0..<w {
                        let o0 = (i * w + x) * 4, om = ((i - 1) * w + x) * 4, op = ((i + 1) * w + x) * 4
                        let d = (y * w + x) * 4
                        for c in 0..<3 {
                            let val = w0 * Double(src[o0 + c]) + wp * Double(src[om + c]) + wn * Double(src[op + c])
                            dst[d + c] = UInt8(max(0, min(255, val.rounded())))
                        }
                        dst[d + 3] = 255
                    }
                }
            }
            return try #require(ctx.makeImage())
        }

        let base = try chat(200, actions: [right], floating: true)
        for (delta, phase) in [(38, 0.01), (146, 0.00)] {
            let moved = try mildResample(chat(200, actions: [left], floating: true), shiftY: delta, phase: phase, spread: 0.12)
            let down = ScrollStitcher(previewWidth: width, allowsUpward: true)
            _ = try down.append(base)
            #expect(try down.append(moved) == .appended(height: height + delta), "down \(delta) ph=\(phase)")
            let up = ScrollStitcher(previewWidth: width, allowsUpward: true)
            _ = try up.append(moved)
            #expect(try up.append(base) == .prepended(height: height + delta), "up \(delta) ph=\(phase)")
        }
    }
}
