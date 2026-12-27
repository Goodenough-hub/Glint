import Foundation
import CoreGraphics
import Testing
@testable import GlintCore

@Suite struct WindowHitMapTests {
    private func info(
        _ id: CGWindowID,
        _ bounds: CGRect = CGRect(x: 20, y: 10, width: 200, height: 100),
        pid: pid_t = 42, layer: Int = 0, alpha: Double = 1, visible: Bool = true
    ) -> [String: Any] {
        [
            kCGWindowNumber as String: NSNumber(value: id),
            kCGWindowOwnerPID as String: NSNumber(value: pid),
            kCGWindowBounds as String: bounds.dictionaryRepresentation,
            kCGWindowLayer as String: NSNumber(value: layer),
            kCGWindowAlpha as String: NSNumber(value: alpha),
            kCGWindowIsOnscreen as String: NSNumber(value: visible),
        ]
    }

    private func map(_ windows: [[String: Any]]) -> WindowHitMap {
        WindowHitMap(windows: windows, excludingPID: 17, primaryScreenTop: 900)
    }

    @Test func frontmostWindowWinsOnlyWhereItOverlaps() {
        let front = info(72, CGRect(x: 10, y: 40, width: 80, height: 80))
        let back = info(11)
        let overlap = CGPoint(x: 45, y: 830)
        let stack = map([front, back])
        #expect(stack.hit(at: overlap)?.id == 72)
        #expect(stack.hit(at: CGPoint(x: 100, y: 830))?.id == 11)
        #expect(map([back, front]).hit(at: overlap)?.id == 11)
        #expect(stack.hit(at: CGPoint(x: 0, y: 800)) == nil)
    }

    @Test func skipsOwnHiddenTransparentAndNonstandardWindowsButAllowsUntitledWindows() {
        let ignored = [
            info(1, pid: 17), info(2, layer: 3), info(3, layer: -1),
            info(4, visible: false), info(5, alpha: 0), info(kCGNullWindowID),
            info(6, CGRect(x: 20, y: 10, width: 23, height: 100)),
            info(7, CGRect(x: 20, y: 10, width: 200, height: 23)),
        ]
        let point = CGPoint(x: 30, y: 880)
        #expect(map(ignored).hit(at: point) == nil)
        let untitled = info(8, CGRect(x: 20, y: 10, width: 24, height: 24), alpha: 0.6)
        #expect(map(ignored + [untitled]).hit(at: point)?.id == 8)
    }

    @Test func quartzEdgesIncludeTopAndLeftButNotBottomOrRight() {
        let stack = map([info(1), info(2, CGRect(x: 220, y: 10, width: 80, height: 100))])
        #expect(stack.hit(at: CGPoint(x: 20, y: 890))?.id == 1)
        #expect(stack.hit(at: CGPoint(x: 219.5, y: 790.5))?.id == 1)
        #expect(stack.hit(at: CGPoint(x: 220, y: 890))?.id == 2)
        #expect(stack.hit(at: CGPoint(x: 20, y: 790)) == nil)
        #expect(stack.hit(at: CGPoint(x: 19.5, y: 840)) == nil)
    }

    @Test func convertsAcrossDisplaysWithoutClippingOrScaling() throws {
        let stack = map([
            info(1, CGRect(x: -120, y: -200, width: 300, height: 360)),
            info(2, CGRect(x: 1550, y: 940, width: 400, height: 200)),
        ])
        let upperLeft = try #require(stack.hit(at: CGPoint(x: -110, y: 1030)))
        #expect(upperLeft.frame == CGRect(x: -120, y: 740, width: 300, height: 360))
        #expect(stack.hit(at: CGPoint(x: 35, y: 810))?.id == upperLeft.id)
        let lowerRight = try #require(stack.hit(at: CGPoint(x: 1675, y: -120)))
        #expect(lowerRight.frame == CGRect(x: 1550, y: -240, width: 400, height: 200))
    }
}
