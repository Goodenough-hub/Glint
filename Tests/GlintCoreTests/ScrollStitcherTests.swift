import CoreGraphics
import Foundation
import Testing
@testable import GlintCore

@Suite struct ScrollStitcherTests {
    // 每一行对应文档中的绝对位置，长图和各次采样用同一份像素规则生成。
    private func page(
        offset: Int = 0, height: Int = 160, fixed: Int = 0,
        horizontalOffset: Int = 0, period: Int? = nil, dither: Bool = false,
        sidebar: Int = 0, overlay: CGRect = .zero, numbered: Bool = false
    ) throws -> CGImage {
        let width = 120
        var data = Data(capacity: width * height * 4)
        for y in 0..<height {
            let row: Int
            if y < fixed {
                row = 700 + y
            } else if y >= height - fixed {
                row = 900 + y - height
            } else {
                row = (y + offset) % (period ?? 4096)
            }
            for x in 0..<width {
                let column = x + horizontalOffset
                if overlay.contains(CGPoint(x: x, y: y)) {
                    data.append(contentsOf: [8, 8, 8, 255])
                    continue
                }
                // 编号列随文档变化，右侧各条目的正文样式完全相同。
                let row = x < sidebar ? y : (numbered && x < 19 ? y + offset : row)
                let blue = UInt8(truncatingIfNeeded: row * 31 + column)
                data.append(dither && x % 17 == 0 ? blue ^ 1 : blue)
                data.append(UInt8(truncatingIfNeeded: column * 19 + row / 8))
                data.append(UInt8(truncatingIfNeeded: row * 23 - column))
                data.append(255)
            }
        }
        let provider = try #require(CGDataProvider(data: data as CFData))
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let bitmap = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        return try #require(CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: width * 4, space: space, bitmapInfo: CGBitmapInfo(rawValue: bitmap),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
        ))
    }

    @Test func stitchesUnevenStepsAndKeepsFixedBarsOnlyOnce() throws {
        let stitcher = ScrollStitcher()
        #expect(try stitcher.append(page(fixed: 20)) == .started)
        for offset in [1, 81, 107, 163] {
            let frame = try page(offset: offset, fixed: 20)
            #expect(try stitcher.append(frame) == .appended(height: 160 + offset))
            #expect(try stitcher.append(frame) == .unchanged)
        }
        let result = try stitcher.finish()
        let expected = try page(height: 323, fixed: 20)
        #expect(result.width == expected.width)
        #expect(result.height == expected.height)
        let pixels = try #require(result.dataProvider?.data)
        let reference = try #require(expected.dataProvider?.data)
        #expect(CFEqual(pixels, reference))
    }

    @Test("首屏、变步长和回滚恢复的整张预览与实际接缝一致，固定栏只出现一次")
    func previewTracksOnlyAcceptedFrames() throws {
        let stitcher = ScrollStitcher(previewWidth: 120)
        for offset in [0, 1, 81, 107] {
            let frame = try page(offset: offset, fixed: 20)
            _ = try stitcher.append(frame)
            let preview = try #require(stitcher.preview)
            let expected = try page(height: 160 + offset, fixed: 20)
            #expect(preview.height == expected.height)
            #expect(CFEqual(preview.dataProvider?.data, expected.dataProvider?.data))
            #expect(try stitcher.append(frame) == .unchanged)
            #expect(try stitcher.append(page(offset: offset + 120, fixed: 20)) == .unmatched)
            #expect(stitcher.preview === preview)
        }
        let expected = try page(height: 267, fixed: 20)
        let result = try stitcher.finish()
        #expect(CFEqual(result.dataProvider?.data, expected.dataProvider?.data))
        #expect(stitcher.preview == nil)
    }

    // 用文档原图一次缩放作为参考，独立于增量预览的分段绘制和接缝选择。
    private func scaledPixels(_ image: CGImage, divisor: Int) throws -> CFData {
        let width = image.width / divisor, height = image.height / divisor
        let space = try #require(image.colorSpace)
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                             bytesPerRow: width * 4, space: space, bitmapInfo: image.bitmapInfo.rawValue))
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return try #require(context.makeImage()?.dataProvider?.data)
    }

    @Test("不足一个预览像素的位移按累计高度折算，不回写已显示的快照")
    func tinyShiftsAccumulateInPreview() throws {
        func frame(_ offset: Int) throws -> CGImage {
            // 标记在文档第 81..<93 行，连续滚动时接缝会穿过它。
            let marker = CGRect(x: 36, y: 81 - offset, width: 48, height: 12)
            return try page(offset: offset, height: 162, fixed: 20, overlay: marker)
        }

        let stitcher = ScrollStitcher(previewWidth: 40)
        let initial = try frame(0)
        _ = try stitcher.append(initial)
        let first = try #require(stitcher.preview)
        for offset in 1...20 {
            _ = try stitcher.append(frame(offset))
            let preview = try #require(stitcher.preview)
            try #require(preview.width == 40 && preview.height == Int((Double(162 + offset) / 3).rounded()))
            let pixels = try #require(preview.dataProvider?.data) as Data
            for y in 28...29 {
                let center = y * preview.bytesPerRow + 20 * 4
                #expect(pixels[center..<(center + 4)].elementsEqual([8, 8, 8, 255]), "位移 \(offset)，预览行 \(y)")
            }
        }
        let original = try scaledPixels(initial, divisor: 3)
        #expect(CFEqual(first.dataProvider?.data, original))
        let latest = try #require(stitcher.preview)
        let pixels = try #require(latest.dataProvider?.data) as Data
        #expect(stride(from: 3, to: pixels.count, by: 4).allSatisfy { pixels[$0] == 255 })
    }

    @Test("预览按比例缩小，达到上限不加入被拒绝的画面，输出仍是原始像素")
    func scaledPreviewAtLimit() throws {
        let stitcher = ScrollStitcher(maxPixels: 120 * 200, previewWidth: 60)
        _ = try stitcher.append(page())
        #expect(throws: ScrollStitcher.Failure.noMovement) { try stitcher.finish() }
        _ = try stitcher.append(page(offset: 40))
        let preview = try #require(stitcher.preview)
        #expect(preview.width == 60 && preview.height == 100)
        #expect(try stitcher.append(page(offset: 45)) == .limitReached)
        #expect(stitcher.preview === preview)
        let result = try stitcher.finish()
        let expected = try page(height: 200)
        let thumbnail = try scaledPixels(expected, divisor: 2)
        #expect(CFEqual(preview.dataProvider?.data, thumbnail))
        #expect(CFEqual(result.dataProvider?.data, expected.dataProvider?.data))
    }

    @Test("相同内容滚动后存在单色阶舍入误差时仍能拼接")
    func toleratesScreenDithering() throws {
        let stitcher = ScrollStitcher()
        #expect(try stitcher.append(page()) == .started)
        #expect(try stitcher.append(page(offset: 35, dither: true)) == .appended(height: 195))
        #expect(try stitcher.finish().height == 195)
    }

    @Test("正文和固定侧栏同时入框时，滚动位移只由正文决定")
    func fixedSidebar() throws {
        let stitcher = ScrollStitcher()
        _ = try stitcher.append(page(fixed: 24, sidebar: 40))
        #expect(try stitcher.append(page(offset: 18, fixed: 24, sidebar: 40)) == .appended(height: 178))
        #expect(try stitcher.append(page(offset: 94, fixed: 24, sidebar: 40)) == .appended(height: 254))
        let result = try stitcher.finish()
        let actual = try #require(result.dataProvider?.data) as Data
        let expected = try #require(page(height: 254, fixed: 24).dataProvider?.data) as Data
        for y in 0..<254 {
            let body = (y * 120 + 40) * 4..<(y + 1) * 120 * 4
            try #require(actual[body] == expected[body])
        }
    }

    @Test("静止时光标闪烁不报错，滚动时局部悬浮内容不阻断正文拼接")
    func ignoresLocalChanges() throws {
        let stitcher = ScrollStitcher(previewWidth: 120)
        _ = try stitcher.append(page())
        let first = try #require(stitcher.preview)
        let caret = CGRect(x: 50, y: 60, width: 2, height: 16)
        #expect(try stitcher.append(page(overlay: caret)) == .unchanged)
        #expect(stitcher.preview === first)
        let badge = CGRect(x: 25, y: 22, width: 16, height: 40)
        #expect(try stitcher.append(page(offset: 36, overlay: badge)) == .appended(height: 196))
        #expect(try stitcher.append(page(offset: 64)) == .appended(height: 224))
        let result = try stitcher.finish()
        let expected = try page(height: 224)
        #expect(CFEqual(result.dataProvider?.data, expected.dataProvider?.data))
    }

    @Test("正文静止时，小块内容独立上移不应生成长图")
    func movingBadgeDoesNotScrollThePage() throws {
        let stitcher = ScrollStitcher(previewWidth: 120)
        _ = try stitcher.append(page(fixed: 64, sidebar: 90))
        let first = try #require(stitcher.preview)
        // 只有右侧 30 × 32 的区域像滚动一样上移，其余画面不动。
        #expect(try stitcher.append(page(offset: 7, fixed: 64, sidebar: 90)) == .unchanged)
        #expect(stitcher.preview === first)
        #expect(throws: ScrollStitcher.Failure.noMovement) { try stitcher.finish() }
    }

    @Test("超过半屏仍有唯一重叠时完整拼接，真正跳过内容时保留上一帧")
    func largeStepsAndRealGap() throws {
        let stitcher = ScrollStitcher(previewWidth: 120)
        _ = try stitcher.append(page())
        for offset in [81, 201, 205] {
            #expect(try stitcher.append(page(offset: offset)) == .appended(height: 160 + offset))
        }
        let accepted = try #require(stitcher.preview)
        #expect(try stitcher.append(page(offset: 390)) == .unmatched)
        #expect(stitcher.preview === accepted)
        #expect(try stitcher.append(page(offset: 240)) == .appended(height: 400))
        let expected = try page(height: 400)
        #expect(CFEqual(stitcher.preview?.dataProvider?.data, expected.dataProvider?.data))
        let result = try stitcher.finish()
        #expect(CFEqual(result.dataProvider?.data, expected.dataProvider?.data))
    }

    private func enqueue(_ image: CGImage, in buffer: ScrollStitcher.Buffer) throws {
        let data = try #require(image.dataProvider?.data) as Data
        try data.withUnsafeBytes { bytes in
            try buffer.push(bgra: bytes, width: image.width, height: image.height, bytesPerRow: image.bytesPerRow)
        }
    }

    @Test("滚轮从聊天底部向上翻时首步可接，预览与成图按阅读顺序排列，固定栏只保留一次")
    func upwardWheel() throws {
        let stitcher = ScrollStitcher(previewWidth: 120, allowsUpward: true)
        let buffer = ScrollStitcher.Buffer()
        let first = 255
        for distance in [0, 1, 3, 7, 26, 57, 106, 144, 174, 255] {
            try enqueue(page(offset: first - distance, height: 706, fixed: 24), in: buffer)
            let update = try buffer.next(for: stitcher)
            try #require(update == (distance == 0 ? .started : .prepended(height: 706 + distance)))
            let expected = try page(offset: first - distance, height: 706 + distance, fixed: 24)
            #expect(CFEqual(stitcher.preview?.dataProvider?.data, expected.dataProvider?.data))
        }
        let result = try stitcher.finish()
        let expected = try page(height: 961, fixed: 24)
        #expect(CFEqual(result.dataProvider?.data, expected.dataProvider?.data))
    }

    @Test("向上拼接可用缓存补帧，回滚不重复，结束后可重新向下拼接")
    func upwardRecovery() throws {
        let stitcher = ScrollStitcher(previewWidth: 60, allowsUpward: true)
        let buffer = ScrollStitcher.Buffer()
        for offset in [208, 128, 48] { try enqueue(page(offset: offset), in: buffer) }
        try #require(try buffer.next(for: stitcher) == .started)
        try #require(try buffer.next(for: stitcher) == .prepended(height: 240))
        try #require(try buffer.next(for: stitcher) == .prepended(height: 320))
        let preview = try #require(stitcher.preview)
        #expect(try stitcher.append(page(offset: 68)) == .unmatched)
        #expect(stitcher.preview === preview)
        #expect(try stitcher.append(page(offset: 48)) == .unchanged)
        #expect(try stitcher.append(page()) == .prepended(height: 368))
        let expected = try page(height: 368)
        let scaled = try scaledPixels(expected, divisor: 2)
        #expect(CFEqual(stitcher.preview?.dataProvider?.data, scaled))
        #expect(CFEqual(try stitcher.finish().dataProvider?.data, expected.dataProvider?.data))
        _ = try stitcher.append(page())
        #expect(try stitcher.append(page(offset: 20)) == .appended(height: 180))
        #expect(try stitcher.append(page(offset: 5)) == .unmatched)
    }

    @Test("消费首屏前缓存已满，也要从原始选区接到最后一帧", arguments: [1, 2, 12])
    func bufferedFirstFrame(capacity: Int) throws {
        let stitcher = ScrollStitcher(previewWidth: 120)
        let buffer = ScrollStitcher.Buffer(byteLimit: 120 * 160 * 4 * capacity)
        for offset in stride(from: 0, through: 104, by: 8) {
            try enqueue(page(offset: offset), in: buffer)
        }
        try #require(try buffer.next(for: stitcher) == .started)
        let first = try page()
        #expect(CFEqual(stitcher.preview?.dataProvider?.data, first.dataProvider?.data))
        try #require(try buffer.next(for: stitcher) == .appended(height: 264))
        let result = try stitcher.finish()
        let expected = try page(height: 264)
        #expect(CFEqual(result.dataProvider?.data, expected.dataProvider?.data))
    }

    @Test("最新帧与上次确认的正文无交集时，回取遮挡前的中间帧补齐同一张长图")
    func bridgesMissingOverlap() throws {
        let stitcher = ScrollStitcher(previewWidth: 120)
        let buffer = ScrollStitcher.Buffer()
        for offset in [0, 48] { try enqueue(page(offset: offset), in: buffer) }
        try #require(try buffer.next(for: stitcher) == .started)
        try #require(try buffer.next(for: stitcher) == .appended(height: 208))
        let batch = try [page(offset: 128), page(offset: 165, horizontalOffset: 3), page(offset: 208)]
        for frame in batch { try enqueue(frame, in: buffer) }
        try #require(try buffer.next(for: stitcher) == .appended(height: 288))
        let update = try buffer.next(for: stitcher)
        try #require(update == .appended(height: 368))
        let expected = try page(height: 368)
        #expect(CFEqual(stitcher.preview?.dataProvider?.data, expected.dataProvider?.data))
        let result = try stitcher.finish()
        #expect(CFEqual(result.dataProvider?.data, expected.dataProvider?.data))
    }

    @Test("能直接接上最新帧时跳过更早的帧；桥接后仍有遮挡时只保留可信预览")
    func bufferedProgress() throws {
        let stitcher = ScrollStitcher(previewWidth: 120)
        let buffer = ScrollStitcher.Buffer()
        for offset in [0, 45, 93] { try enqueue(page(offset: offset), in: buffer) }
        _ = try buffer.next(for: stitcher)
        #expect(try buffer.next(for: stitcher) == .appended(height: 253))
        try enqueue(page(offset: 169), in: buffer)
        try enqueue(page(offset: 210, horizontalOffset: 3), in: buffer)
        try #require(try buffer.next(for: stitcher) == .appended(height: 329))
        let accepted = try #require(stitcher.preview)
        #expect(try buffer.next(for: stitcher) == .unmatched)
        #expect(stitcher.preview === accepted)
        let result = try stitcher.finish()
        let expected = try page(height: 329)
        #expect(CFEqual(result.dataProvider?.data, expected.dataProvider?.data))
    }

    @Test("缓存超出容量后不靠已淘汰的帧猜测间距，回到重叠区仍可继续")
    func evictedBridge() throws {
        let stitcher = ScrollStitcher(previewWidth: 120)
        let buffer = ScrollStitcher.Buffer(byteLimit: 120 * 160 * 4 * 2)
        try enqueue(page(), in: buffer)
        _ = try buffer.next(for: stitcher)
        let first = stitcher.preview
        for offset in [90, 170, 240] { try enqueue(page(offset: offset), in: buffer) }
        #expect(try buffer.next(for: stitcher) == .unmatched)
        #expect(stitcher.preview === first)
        try enqueue(page(offset: 105), in: buffer)
        #expect(try buffer.next(for: stitcher) == .appended(height: 265))
        let result = try stitcher.finish()
        let expected = try page(height: 265)
        #expect(CFEqual(result.dataProvider?.data, expected.dataProvider?.data))
    }

    @Test func stationaryFramesDoNotProduceALongImage() throws {
        let stitcher = ScrollStitcher()
        #expect(try stitcher.append(page()) == .started)
        #expect(try stitcher.append(page()) == .unchanged)
        #expect(throws: ScrollStitcher.Failure.noMovement) { try stitcher.finish() }
    }

    @Test func rejectsMisalignmentWithoutLosingLastGoodFrame() throws {
        let stitcher = ScrollStitcher()
        #expect(try stitcher.append(page(offset: 40)) == .started)
        #expect(try stitcher.append(page(offset: 32)) == .unmatched)
        #expect(try stitcher.append(page(offset: 59, horizontalOffset: 1)) == .unmatched)
        #expect(try stitcher.append(page(offset: 205)) == .unmatched)
        #expect(try stitcher.append(page(offset: 60)) == .appended(height: 180))
        #expect(try stitcher.finish().height == 180)
    }

    @Test("编号列表正文重复时按不同的编号对齐，不丢行也不多拼")
    func distinguishesSimilarRows() throws {
        let stitcher = ScrollStitcher(previewWidth: 120)
        _ = try stitcher.append(page(period: 16, numbered: true))
        let caret = CGRect(x: 50, y: 145, width: 2, height: 12)
        for offset in [3, 15, 31, 106] {
            let frame = try page(offset: offset, period: 16, overlay: offset == 3 ? caret : .zero, numbered: true)
            #expect(try stitcher.append(frame) == .appended(height: 160 + offset))
        }
        let accepted = try #require(stitcher.preview)
        #expect(try stitcher.append(page(offset: 94, period: 16, numbered: true)) == .unmatched)
        #expect(try stitcher.append(page(offset: 320, period: 16, numbered: true)) == .unmatched)
        #expect(stitcher.preview === accepted)
        let expected = try page(height: 266, period: 16, numbered: true)
        let result = try stitcher.finish()
        #expect(CFEqual(result.dataProvider?.data, expected.dataProvider?.data))
    }

    private func drawFrame(_ draw: (CGContext) -> Void) throws -> CGImage {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(CGContext(data: nil, width: 120, height: 192, bitsPerComponent: 8,
                                             bytesPerRow: 480, space: space,
                                             bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue |
                                                 CGImageAlphaInfo.premultipliedFirst.rawValue))
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 120, height: 192))
        draw(context)
        return try #require(context.makeImage())
    }

    // 弹窗里只有编号和日期两列的笔画不同。鼠标不动时，底色随指针下的条目切换。
    private func popup(_ offset: Int, hover: Int? = nil, shadow: Bool = false, repeated: Bool = false) throws -> CGImage {
        try drawFrame { context in
            for row in 0..<24 {
                let y = 192 - (row + 1) * 32 + offset
                let number = repeated ? 0 : row
                context.setFillColor(gray: 0.18, alpha: 1)
                context.fill(CGRect(x: 9, y: y + 10, width: 16 + number, height: 5))
                context.fill(CGRect(x: 54, y: y + 10, width: 12 + number * 5 % 16, height: 5))
                context.fill(CGRect(x: 9, y: y + 18, width: 88, height: 3))
                context.setFillColor(gray: 0.88, alpha: 1)
                context.fill(CGRect(x: 5, y: y, width: 110, height: 1))
                if let hover, row == (offset + hover) / 32 {
                    context.setFillColor(red: 0.1, green: 0.45, blue: 0.93, alpha: 0.12)
                    context.fill(CGRect(x: 4, y: y + 1, width: 112, height: 30))
                }
            }
            if shadow {
                for j in 0..<16 {
                    context.setFillColor(gray: 0, alpha: CGFloat(16 - j) / 160)
                    for y in [j, 191 - j] { context.fill(CGRect(x: 0, y: y, width: 120, height: 1)) }
                }
            }
        }
    }

    @Test("同一弹窗滚过高亮行和边缘阴影时，编号连续，不能把重复的分隔线当作正文",
          arguments: [(true, false), (false, true), (true, true)])
    func scrollingPopup(highlight: Bool, shadow: Bool) throws {
        let stitcher = ScrollStitcher(previewWidth: 120)
        let hover = highlight ? 92 : nil
        _ = try stitcher.append(popup(0, hover: hover, shadow: shadow))
        for offset in stride(from: 12, through: 384, by: 12) {
            let frame = try popup(offset, hover: hover, shadow: shadow)
            let update = try stitcher.append(frame)
            try #require(update == .appended(height: 192 + offset), "位移 \(offset)")
        }
        let last = stitcher.preview
        #expect(try stitcher.append(popup(372, hover: hover, shadow: shadow)) == .unmatched)
        #expect(stitcher.preview === last)
        let result = try stitcher.finish()
        let data = try #require(result.dataProvider?.data) as Data
        // 对照无高亮的正文。合成时可保留端点的高亮，不能沿着接缝反复写入同一块底色。
        let reference = try #require(popup(192).dataProvider?.data) as Data
        for y in 0..<192 {
            let start = (y + 192) * 480
            try #require(data[start..<(start + 480)] == reference[(y * 480)..<((y + 1) * 480)])
        }
    }

    @Test("短弹窗大步滚过阴影和悬停时，编号要连续，不能把 102 像素当成 6 像素",
          arguments: [72, 102])
    func largePopupSteps(step: Int) throws {
        let stitcher = ScrollStitcher(previewWidth: 120)
        var sources = [Int: Data]()
        for offset in stride(from: 0, through: 420, by: step) {
            let image = try popup(offset, hover: 92, shadow: true)
            sources[offset] = try #require(image.dataProvider?.data) as Data
            let update = try stitcher.append(image)
            try #require(update == (offset == 0 ? .started : .appended(height: 192 + offset)), "位移 \(offset)")
        }
        try checkOriginalRows(stitcher, sources: sources)
    }

    private func checkOriginalRows(_ stitcher: ScrollStitcher, sources: [Int: Data]) throws {
        let preview = try #require(stitcher.preview)
        let result = try stitcher.finish()
        try #require(result.height == 192 + (sources.keys.max() ?? 0))
        #expect(CFEqual(result.dataProvider?.data, preview.dataProvider?.data))
        let pixels = try #require(result.dataProvider?.data) as Data
        for y in 0..<result.height {
            let line = pixels[(y * 480)..<((y + 1) * 480)]
            let original = sources.contains { offset, data in
                let row = y - offset
                return (0..<192).contains(row) && data[(row * 480)..<((row + 1) * 480)] == line
            }
            try #require(original, "第 \(y) 行不在原图对应位置")
        }
    }

    @Test("相似条目回滚或跳过整屏时，不能把不同的编号当作浮层",
          arguments: [(179, 89, true), (60, 270, true), (0, 207, false)])
    func rejectsWrongPopupRows(from: Int, to: Int, decorated: Bool) throws {
        let stitcher = ScrollStitcher(previewWidth: 120)
        let hover = decorated ? 92 : nil
        _ = try stitcher.append(popup(from, hover: hover, shadow: decorated))
        let first = try #require(stitcher.preview)
        #expect(try stitcher.append(popup(to, hover: hover, shadow: decorated)) == .unmatched)
        #expect(stitcher.preview === first)
        #expect(throws: ScrollStitcher.Failure.noMovement) { try stitcher.finish() }
    }

    @Test("大步滚动时有干净的原图可选，悬停底色和阴影不应反复出现在正文中")
    func popupSeamsAvoidHover() throws {
        let stitcher = ScrollStitcher(previewWidth: 120)
        for offset in stride(from: 0, through: 420, by: 60) {
            _ = try stitcher.append(popup(offset, hover: 92, shadow: true))
        }
        let preview = try #require(stitcher.preview)
        let result = try stitcher.finish()
        try #require(result.height == 612)
        #expect(CFEqual(result.dataProvider?.data, preview.dataProvider?.data))
        let pixels = try #require(result.dataProvider?.data) as Data
        let reference = try #require(popup(192).dataProvider?.data) as Data
        let differences = (0..<192).filter { y in
            let start = (192 + y) * 480
            return pixels[start..<(start + 480)] != reference[(y * 480)..<((y + 1) * 480)]
        }
        #expect(differences.isEmpty, "正文中间有 \(differences.count) 行变色")
    }

    @Test("仅高亮跳动或完全重复的项目不能推动拼接进度")
    func popupWithoutUniqueMotion() throws {
        let stitcher = ScrollStitcher(previewWidth: 120)
        _ = try stitcher.append(popup(0, hover: 92, repeated: true))
        let first = stitcher.preview
        _ = try stitcher.append(popup(0, hover: 127, repeated: true))
        _ = try stitcher.append(popup(12, hover: 92, repeated: true))
        #expect(stitcher.preview === first)
        #expect(throws: ScrollStitcher.Failure.noMovement) { try stitcher.finish() }
    }

    @Test("表格短重叠中两列数值都错位时，不能把它们当作一处光标变化")
    func distinguishesSeparatedColumns() throws {
        func table(offset: Int) throws -> CGImage {
            try drawFrame { context in
                context.setFillColor(gray: 0.15, alpha: 1)
                for row in 0..<12 {
                    let y = 175 - row * 40 + offset
                    context.fill(CGRect(x: 10, y: y, width: 20 + row, height: 6))
                    context.fill(CGRect(x: 66, y: y, width: 20 + row, height: 6))
                    context.fill(CGRect(x: 10, y: y - 7, width: 95, height: 3))
                    context.fill(CGRect(x: 10, y: y - 14, width: 64, height: 3))
                }
            }
        }

        let stitcher = ScrollStitcher()
        _ = try stitcher.append(table(offset: 0))
        // 反向 149 像素也能对上重复正文，但剩下的两列数值分别落在不同位置。
        #expect(try stitcher.append(table(offset: 11)) == .appended(height: 203))
        #expect(try stitcher.append(table(offset: 0)) == .unmatched)
        #expect(try stitcher.finish().height == 203)
    }

    @Test("表格分隔线在相邻像素间重新分配颜色时，以正文位置累计高度", arguments: [1, 2])
    func fractionalTableEdges(lineHeight: Int) throws {
        func table(offset: Int, fraction: CGFloat, extraWidth: Int = 0) throws -> CGImage {
            try drawFrame { context in
                for row in 0..<24 {
                    let y = 180 - row * 24 + offset
                    // 文字按整像素栅格化，横线按实际的分数像素位置抗锯齿。
                    context.setFillColor(gray: 0.15, alpha: 1)
                    context.fill(CGRect(x: 10 + row * 7 % 51, y: y - 13, width: 22 + row + extraWidth, height: 7))
                    context.setFillColor(gray: 0.75, alpha: 1)
                    context.fill(CGRect(x: 0, y: CGFloat(y) + fraction, width: 120, height: CGFloat(lineHeight)))
                }
            }
        }

        let stitcher = ScrollStitcher()
        _ = try stitcher.append(table(offset: 0, fraction: 0))
        #expect(try stitcher.append(table(offset: 0, fraction: 0.5)) == .unchanged)
        // 每行正文也变了，不能只凭等间距的分隔线追加。
        #expect(try stitcher.append(table(offset: 17, fraction: 0.75, extraWidth: 3)) == .unmatched)
        #expect(try stitcher.append(table(offset: 17, fraction: 0.75)) == .appended(height: 209))
        #expect(try stitcher.append(table(offset: 17, fraction: 0.25)) == .unchanged)
        #expect(try stitcher.append(table(offset: 73, fraction: 0.25)) == .appended(height: 265))
        #expect(try stitcher.append(table(offset: 56, fraction: 0)) == .unmatched)
        #expect(try stitcher.append(table(offset: 280, fraction: 0.5)) == .unmatched)
        #expect(try stitcher.finish().height == 265)
    }

    @Test("只有单像素笔画时，整行上移不能被当作分隔线重绘")
    func scrollsThinStrokes() throws {
        func strokes(offset: Int) throws -> CGImage {
            try drawFrame { context in
                context.setFillColor(gray: 0.15, alpha: 1)
                for row in 0..<12 {
                    context.fill(CGRect(x: 10, y: 8 + row * 16 + offset, width: 18 + row * 6, height: 1))
                }
            }
        }

        let stitcher = ScrollStitcher()
        _ = try stitcher.append(strokes(offset: 0))
        #expect(try stitcher.append(strokes(offset: 1)) == .appended(height: 193))
        #expect(try stitcher.append(strokes(offset: 0)) == .unmatched)
        #expect(try stitcher.finish().height == 193)
    }

    private func messages(offset: Int, fraction: CGFloat, gray: CGFloat = 0.91) throws -> CGImage {
        try drawFrame { context in
            for row in 0..<12 {
                let y = 162 - row * 32 + offset
                context.setFillColor(gray: gray, alpha: 1)
                let rect = CGRect(x: 12, y: CGFloat(y) + fraction, width: 76, height: 24)
                context.addPath(CGPath(roundedRect: rect, cornerWidth: 7, cornerHeight: 7, transform: nil))
                context.fillPath()
                context.setFillColor(gray: 0.15, alpha: 1)
                context.fill(CGRect(x: 20, y: y + 10, width: 10 + row * 4, height: 4))
            }
        }
    }

    @Test("末帧气泡底色相差一个色阶且圆角重绘，预览和成图都要接上最后 40 像素")
    func ditheredBubbleTail() throws {
        let first = try messages(offset: 0, fraction: 0.625, gray: 237 / 255)
        let last = try messages(offset: 40, fraction: 0, gray: 236 / 255)
        let stitcher = ScrollStitcher(previewWidth: 120)
        _ = try stitcher.append(first)
        let update = try stitcher.append(last)
        try #require(update == .appended(height: 232))
        try checkOriginalRows(stitcher, sources: [
            0: try #require(first.dataProvider?.data) as Data,
            40: try #require(last.dataProvider?.data) as Data
        ])
    }

    @Test("气泡圆角重绘不增加高度，正文真正上移一个像素时仍能接上")
    func fractionalBubbleEdges() throws {
        let stitcher = ScrollStitcher(previewWidth: 120)
        _ = try stitcher.append(messages(offset: 0, fraction: 0))
        let first = try #require(stitcher.preview)
        for fraction in [0.55, 0.75, 0.9] {
            #expect(try stitcher.append(messages(offset: 0, fraction: fraction)) == .unchanged)
        }
        #expect(stitcher.preview === first)
        #expect(try stitcher.append(messages(offset: 1, fraction: 0)) == .appended(height: 193))
        #expect(try stitcher.append(messages(offset: 17, fraction: 0.9)) == .appended(height: 209))
        #expect(try stitcher.append(messages(offset: 48, fraction: 0)) == .appended(height: 240))
        #expect(try stitcher.finish().height == 240)
    }

    @Test("完全重复的列表不能因为短重叠恰好避开了光标就多拼一行")
    func rejectsAmbiguousListWithCaret() throws {
        let stitcher = ScrollStitcher(previewWidth: 120)
        _ = try stitcher.append(page(period: 90))
        let before = try #require(stitcher.preview)
        // 移动 3 像素后，按 93 像素对齐会避开光标，看似毫无误差。
        let caret = CGRect(x: 50, y: 145, width: 2, height: 12)
        #expect(try stitcher.append(page(offset: 3, period: 90, overlay: caret)) == .unmatched)
        #expect(stitcher.preview === before)
        #expect(throws: ScrollStitcher.Failure.noMovement) { try stitcher.finish() }
    }

    @Test func rejectsMultiplePlausibleOffsets() throws {
        let stitcher = ScrollStitcher()
        #expect(try stitcher.append(page(period: 16)) == .started)
        #expect(try stitcher.append(page(offset: 16, period: 16)) == .unchanged)
        #expect(try stitcher.append(page(offset: 3, period: 16)) == .unmatched)
    }

    @Test func checksLimitsBeforeExtendingTheImage() throws {
        let stitcher = ScrollStitcher(maxPixels: 120 * 200)
        #expect(try stitcher.append(page()) == .started)
        #expect(throws: ScrollStitcher.Failure.sizeChanged) { try stitcher.append(page(height: 159)) }
        #expect(try stitcher.append(page(offset: 40)) == .appended(height: 200))
        #expect(try stitcher.append(page(offset: 41)) == .limitReached)
        #expect(try stitcher.finish().height == 200)
    }
}
