import Foundation
import CoreGraphics
import Testing
@testable import BarLensCore

@Suite struct CoreTests {
    @Test func defaultConfigMatchesOneMenuEntry() {
        let config = Config()
        #expect(config.entryCount == 1)
        #expect(config.menuEntries.first?.id == "home")
        #expect(config.menuEntries.first?.modules == [.shot, .cpu])
        #expect(config.barModuleCount == 2)
    }

    @Test func placementsBuildCombinedAndIndependentEntries() {
        let config = Config.presets.first { $0.id == "mix" }!.config
        let entries = config.menuEntries
        #expect(entries.map(\.id) == ["home", "shot", "ssd"])
        #expect(entries[0].modules == [.cpu, .mem])
        #expect(entries[1].modules == [.shot])
        #expect(entries[2].modules == [.ssd])
        #expect(config.barModuleCount == 4)
    }

    @Test func panelOnlyEverythingHidesMenuBarEntries() {
        let config = Config(shot: .panelOnly, cpu: .panelOnly, mem: .panelOnly, ssd: .panelOnly, net: .panelOnly)
        #expect(config.menuEntries.isEmpty)
        #expect(config.entryCount == 0)
        #expect(config.barModuleCount == 0)
    }

    @Test func configCodableRoundTrip() throws {
        let config = Config(shot: .independent, cpu: .combined, mem: .panelOnly, ssd: .independent, net: .combined, compact: false, colorTint: false)
        let data = try JSONEncoder().encode(config)
        let decoded = try JSONDecoder().decode(Config.self, from: data)
        #expect(decoded == config)
    }

    @Test func cpuDeltaComputesPercentagesIncludingNice() throws {
        let previous = CPUTicks(user: 100, system: 50, idle: 850, nice: 0)
        let current = CPUTicks(user: 130, system: 70, idle: 880, nice: 20)
        let load = try #require(previous.delta(to: current))
        #expect(abs(load.user - 50) < 0.001)
        #expect(abs(load.system - 20) < 0.001)
        #expect(abs(load.idle - 30) < 0.001)
        #expect(abs(load.active - 70) < 0.001)
    }

    @Test func cpuDeltaRejectsResetAndZeroInterval() {
        let previous = CPUTicks(user: 500, system: 500, idle: 500)
        #expect(previous.delta(to: CPUTicks(user: 10, system: 10, idle: 10)) == nil)
        #expect(previous.delta(to: previous) == nil)
    }

    @Test func historyKeepsFixedCapacity() {
        var history = History(capacity: 3)
        for index in 1...5 {
            history.append(cpuUser: Double(index), cpuSystem: 1, memUsed: 2, netDown: 3, netUp: 4)
        }
        #expect(history.cpuUser == [3, 4, 5])
        #expect(history.cpuSystem.count == 3)
        history.appendGap()
        #expect(history.cpuUser.last?.isNaN == true)
        #expect(history.cpuUser.count == 3)
    }

    @Test func byteFormatting() {
        #expect(ByteFormat.string(0) == "0 B")
        #expect(ByteFormat.string(1024) == "1.0 KB")
        #expect(ByteFormat.string(16 * 1024 * 1024 * 1024) == "16.0 GB")
        #expect(ByteFormat.string(212 * 1024 * 1024 * 1024) == "212 GB")
        #expect(ByteFormat.rate(2.4 * 1024 * 1024) == "2.4 MB/s")
        #expect(ByteFormat.compact(8.6 * 1024 * 1024 * 1024) == "8.6G")
        #expect(ByteFormat.percent(17.6) == "18%")
        #expect(ByteFormat.percent(140) == "100%")
    }

    @Test func durationFormatting() {
        #expect(DurationFormat.uptime(14 * 86_400 + 6 * 3600 + 42 * 60) == "14 天 06:42")
        #expect(DurationFormat.uptime(3 * 3600 + 12 * 60) == "3 小时 12 分")
    }

    @Test func pixelRectConvertsRetinaBottomLeftSelection() {
        let rect = CaptureGeometry.pixelRect(
            selection: CGRect(x: 100, y: 200, width: 400, height: 300),
            pointSize: CGSize(width: 1440, height: 900),
            pixelSize: CGSize(width: 2880, height: 1800)
        )
        // 选择区顶部在图像顶部 1800 - (200+300)*2 = 800
        #expect(rect == PixelRect(x: 200, y: 800, width: 800, height: 600))
    }

    @Test func pixelRectClampsOutOfBoundsAndRejectsEmpty() {
        let rect = CaptureGeometry.pixelRect(
            selection: CGRect(x: -50, y: 850, width: 200, height: 200),
            pointSize: CGSize(width: 1440, height: 900),
            pixelSize: CGSize(width: 1440, height: 900)
        )
        #expect(rect == PixelRect(x: 0, y: 0, width: 150, height: 50))
        #expect(CaptureGeometry.pixelRect(
            selection: CGRect(x: 100, y: 100, width: 0.2, height: 10),
            pointSize: CGSize(width: 1440, height: 900),
            pixelSize: CGSize(width: 2880, height: 1800)
        ) == nil)
        #expect(CaptureGeometry.pixelRect(
            selection: CGRect(x: 2000, y: 2000, width: 50, height: 50),
            pointSize: CGSize(width: 1440, height: 900),
            pixelSize: CGSize(width: 2880, height: 1800)
        ) == nil)
    }

    @Test func panelPlacementClampsToVisibleFrame() {
        let frame = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let anchor = CGRect(x: 1380, y: 875, width: 52, height: 24)
        let placement = CaptureGeometry.panelPlacement(
            panelSize: CGSize(width: 352, height: 520),
            anchor: anchor,
            visibleFrame: frame
        )
        #expect(placement.frame.maxX == frame.maxX - 8)
        #expect(placement.frame.maxY <= anchor.minY)
        #expect(placement.tailX <= placement.frame.width - 20)
        #expect(placement.tailX >= 20)
    }

    @Test func panelPlacementKeepsMenuBarAnchorBelowMenuBar() {
        let visible = CGRect(x: 0, y: 0, width: 1440, height: 863)
        let anchor = CGRect(x: 1380, y: 875, width: 52, height: 24)
        let placement = CaptureGeometry.panelPlacement(
            panelSize: CGSize(width: 352, height: 420),
            anchor: anchor,
            visibleFrame: visible,
            gap: 4
        )
        #expect(placement.frame.maxY == visible.maxY - 4)
        #expect(placement.frame.maxY - placement.frame.height >= visible.minY + 8)
    }
}

private extension CPUTicks {
    func delta(to current: CPUTicks) -> CPULoad? {
        current.delta(from: self)
    }
}
