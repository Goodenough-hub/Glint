import Foundation
import Testing
@testable import GlintCore

struct CaptureTargetTests {
    @Test("重复截图使用原屏幕局部坐标，录制选区按左上角计，输出保留 Retina 像素")
    func target() throws {
        let size = CGSize(width: 1440, height: 900)
        let target = try #require(CaptureTarget(displayID: 42, pointSize: size,
            selection: CGRect(x: 14, y: 200, width: 300, height: 100)))
        #expect(target.sourceRect == CGRect(x: 14, y: 600, width: 300, height: 100))
        #expect(target.pixels(in: CGSize(width: 2880, height: 1800)) == CGRect(x: 28, y: 1200, width: 600, height: 200))
        #expect(target.matches(displayID: 42, pointSize: size))
        #expect(!target.matches(displayID: 43, pointSize: size))
        #expect(!target.matches(displayID: 42, pointSize: CGSize(width: 1280, height: 800)))
        #expect(CaptureTarget(displayID: 42, pointSize: size, selection: .zero) == nil)
        #expect(CaptureTarget(displayID: 42, pointSize: size, selection: CGRect(x: -1, y: 0, width: 100, height: 100)) == nil)
    }

    @Test("滚动预览优先靠右，贴右边时移到左侧，副屏负坐标不越界")
    func scrollPreviewSides() {
        let screen = CGRect(x: -1440, y: -300, width: 1440, height: 860)
        let selection = CGRect(x: -930, y: -290, width: 400, height: 300)
        let right = CaptureGeometry.scrollPreviewFrame(for: selection, in: screen)
        #expect(screen.contains(right) && right.minX > selection.maxX)
        let edge = selection.offsetBy(dx: 500, dy: 540)
        let left = CaptureGeometry.scrollPreviewFrame(for: edge, in: screen)
        #expect(screen.contains(left) && left.maxX < edge.minX)
    }

    @Test("全宽选区优先让出正文，满屏时缩小面板且按钮留在可见区域")
    func scrollPreviewFallback() {
        let screen = CGRect(x: 0, y: 25, width: 1200, height: 800)
        let wide = CGRect(x: 0, y: 385, width: 1200, height: 440)
        let below = CaptureGeometry.scrollPreviewFrame(for: wide, in: screen)
        #expect(screen.contains(below) && below.maxY < wide.minY)
        let full = CaptureGeometry.scrollPreviewFrame(for: screen, in: screen)
        #expect(screen.contains(full) && full.height < below.height)
    }

    @Test("倒计时按秒显示，取消时不触发拍摄")
    @MainActor func countdown() async throws {
        var ticks: [Int] = []
        try await CaptureCountdown.run(seconds: 3, tick: { ticks.append($0) }, wait: {})
        #expect(ticks == [3, 2, 1])
        ticks.removeAll()
        do {
            try await CaptureCountdown.run(seconds: 3, tick: { ticks.append($0) }, wait: { throw CancellationError() })
            Issue.record("取消后不应进入拍摄阶段")
        } catch is CancellationError {
            #expect(ticks == [3])
        }
    }
}
