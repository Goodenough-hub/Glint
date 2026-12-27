import Foundation
import Testing
@testable import GlintCore

struct CaptureDragTests {
    let bounds = CGRect(x: 0, y: 0, width: 800, height: 600)
    let region = CGRect(x: 100, y: 120, width: 200, height: 160)

    @Test("八个控制点只改变相应边，保留按下时的光标偏移")
    func resize() {
        for x in [100, 200, 300] {
            for y in [120, 200, 280] where x != 200 || y != 200 {
                let start = CGPoint(x: x + 2, y: y - 2)
                let drag = CaptureDrag(start: start, selection: region)
                let result = drag.rect(at: CGPoint(x: x + 14, y: y - 12), in: bounds)
                #expect(result.minX == (x == 100 ? 112 : 100))
                #expect(result.maxX == (x == 300 ? 312 : 300))
                #expect(result.minY == (y == 120 ? 110 : 120))
                #expect(result.maxY == (y == 280 ? 270 : 280))
            }
        }
    }

    @Test("移动保留尺寸，缩放不能越界或翻转")
    func limits() {
        let move = CaptureDrag(start: CGPoint(x: 180, y: 150), selection: region)
        #expect(move.rect(at: CGPoint(x: -100, y: 700), in: bounds) == CGRect(x: 0, y: 440, width: 200, height: 160))
        let corner = CaptureDrag(start: region.origin, selection: region)
        #expect(corner.rect(at: CGPoint(x: 500, y: -10), in: bounds) == CGRect(x: 288, y: 0, width: 12, height: 280))
    }

    @Test("在外侧反向重选，过小的选区保留上一次结果")
    func replace() {
        let drag = CaptureDrag(start: CGPoint(x: 400, y: 320), selection: region)
        #expect(drag.kind == .new)
        #expect(drag.rect(at: CGPoint(x: -50, y: 80), in: bounds) == CGRect(x: 0, y: 80, width: 400, height: 240))
        #expect(drag.committed(at: CGPoint(x: 399, y: 330), in: bounds) == region)
        #expect(CaptureDrag(start: .zero, selection: .zero).committed(at: .zero, in: bounds).isEmpty)
    }
}
