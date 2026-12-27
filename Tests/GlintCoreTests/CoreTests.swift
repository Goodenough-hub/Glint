import Foundation
import CoreGraphics
import Testing
@testable import GlintCore

@Suite struct CoreTests {
    @Test("按物理内存取前三名，不按 CPU 排序，也不合并同名进程")
    func physicalMemoryRanking() {
        let samples = [
            ProcessSample(pid: 1, name: "CPU", cpuPercent: 98, footprint: 10),
            ProcessSample(pid: 2, name: "Helper", cpuPercent: 5, footprint: 80),
            ProcessSample(pid: 3, name: "App", cpuPercent: 2, footprint: 120),
            ProcessSample(pid: 4, name: "Helper", cpuPercent: 0, footprint: 90),
        ]
        #expect(ProcessSample.topByFootprint(samples, limit: 3).map(\.pid) == [3, 4, 2])
        #expect(ProcessSample.topByFootprint([], limit: 3).isEmpty)
    }

    @Test("按 CPU 与网络总带宽排序取 Top 5，排除零带宽并保留同名不同 PID")
    func cpuAndNetworkRanking() {
        let samples = [
            ProcessSample(pid: 1, name: "IdleNet", cpuPercent: 12, footprint: 0, netDownPerSecond: 0, netUpPerSecond: 0),
            ProcessSample(pid: 2, name: "Proxy", cpuPercent: 3, footprint: 0, netDownPerSecond: 800, netUpPerSecond: 400),
            ProcessSample(pid: 3, name: "Browser", cpuPercent: 45, footprint: 0, netDownPerSecond: 500, netUpPerSecond: 100),
            ProcessSample(pid: 4, name: "Browser", cpuPercent: 20, footprint: 0, netDownPerSecond: 200, netUpPerSecond: 900),
            ProcessSample(pid: 5, name: "Sync", cpuPercent: 8, footprint: 0, netDownPerSecond: 300, netUpPerSecond: 50),
            ProcessSample(pid: 6, name: "Daemon", cpuPercent: 15, footprint: 0, netDownPerSecond: 100, netUpPerSecond: 50),
            ProcessSample(pid: 7, name: "Low", cpuPercent: 1, footprint: 0, netDownPerSecond: 20, netUpPerSecond: 10),
        ]
        #expect(ProcessSample.topByCPU(samples, limit: 5).map(\.pid) == [3, 4, 6, 1, 5])
        #expect(ProcessSample.topByNetwork(samples, limit: 5).map(\.pid) == [2, 4, 3, 5, 6])
        #expect(ProcessSample.topByNetwork([samples[0]], limit: 5).isEmpty)
    }

    @Test("解析 nettop CSV 支持进程名含点号、忽略异常行，并在 PID 复用或计数回退时跳过")
    func nettopParsingAndRates() {
        let csv = """
        ,bytes_in,bytes_out,
        com.apple.WebKi.1508,1000,200,
        verge-mihomo.52782,5000,3000,
        bad_line,1,2
        no_pid,100,200,
        com.apple.WebKi.1508,250,50,
        daemon.42,800,100,
        restarted.99,900,900,
        """
        let current = ProcessNetworkCounter.parse(csv: csv)
        #expect(current.count == 4)
        #expect(current[1508]?.name == "com.apple.WebKi")
        #expect(current[1508]?.down == 1250)
        #expect(current[1508]?.up == 250)
        #expect(current[52782]?.down == 5000)

        let previous: [Int32: ProcessNetworkCounter.Entry] = [
            1508: .init(name: "com.apple.WebKi", down: 250, up: 50, start: 10),
            52782: .init(name: "verge-mihomo", down: 6000, up: 1000, start: 20), // 计数回退
            42: .init(name: "daemon", down: 200, up: 100), // 无启动时间，名称一致
            99: .init(name: "old-proc", down: 0, up: 0), // 同 PID 不同进程名
        ]
        var curWithStarts = current
        curWithStarts[1508]?.start = 10
        curWithStarts[52782]?.start = 20

        let rates = ProcessNetworkCounter.rates(current: curWithStarts, previous: previous, elapsed: 2)
        #expect(rates.count == 2)
        #expect(rates[1508] == .init(name: "com.apple.WebKi", downPerSecond: 500, upPerSecond: 100))
        #expect(rates[42] == .init(name: "daemon", downPerSecond: 300, upPerSecond: 0))
    }

    @Test("关闭启动窗口后仍可找回全部隐藏的菜单栏模块")
    func launchWithHiddenMenu() throws {
        var general = GeneralPreferences()
        general.openAtLaunch = false
        let data = try JSONEncoder().encode(general)
        let restored = try JSONDecoder().decode(GeneralPreferences.self, from: data)
        var layout = Config()
        #expect(!restored.shouldOpenSettings(layout: layout))
        for id in layout.order { layout.setVisible(false, for: id) }
        #expect(restored.shouldOpenSettings(layout: layout))
        layout.setVisible(true, for: .net)
        #expect(!restored.shouldOpenSettings(layout: layout))
    }

    @Test func defaultConfigMatchesOneMenuEntry() {
        let config = Config()
        #expect(config.entryCount == 1)
        #expect(config.menuEntries.first?.id == "home")
        #expect(config.menuEntries.first?.modules == [.shot, .cpu])
        #expect(config.barModuleCount == 2)
    }

    @Test("不同应用与独立入口不能共用菜单栏位置标识")
    func statusItemPositionIdentity() {
        let slots = Config.presets.first { $0.id == "four" }!.config.menuEntries.indices
        let app = slots.map { MenuEntry.autosaveName(bundleID: "app.glint", slot: $0) }
        let copy = slots.map { MenuEntry.autosaveName(bundleID: "app.glint.test", slot: $0) }
        #expect(Set(app).count == slots.count)
        #expect(Set(app).isDisjoint(with: copy))
    }

    @Test func placementsBuildCombinedAndIndependentEntries() {
        let config = Config.presets.first { $0.id == "mix" }!.config
        let entries = config.menuEntries
        #expect(entries.map(\.id) == ["shot", "home", "ssd"])
        #expect(entries[0].modules == [.shot])
        #expect(entries[1].modules == [.cpu, .mem])
        #expect(entries[2].modules == [.ssd])
        #expect(config.barModuleCount == 4)
    }

    @Test func orderedGroupsHaveDistinctAnchorsAndOpenOverview() throws {
        let data = Data(#"{"shot":0,"cpu":2,"mem":0,"ssd":1,"net":0,"compact":true,"colorTint":false,"order":["net","ssd","mem","cpu","shot"]}"#.utf8)
        let config = try JSONDecoder().decode(Config.self, from: data)
        let entries = config.menuEntries
        #expect(entries.map(\.modules) == [[.net, .mem], [.cpu], [.shot]])
        #expect(Set(entries.map(\.id)).count == 3)
        #expect(entries.map(\.page) == [.home, .cpu, .home])
        for entry in entries {
            #expect(PanelPage(entryID: entry.id) == entry.page)
        }
    }

    @Test func legacyLayoutKeepsMergedModulesTogetherAndPreservesStyle() throws {
        let data = Data(#"{"shot":0,"cpu":2,"mem":0,"ssd":1,"net":2,"compact":false,"colorTint":false}"#.utf8)
        let config = try JSONDecoder().decode(Config.self, from: data)
        #expect(config.menuEntries.map(\.modules) == [[.shot, .mem], [.cpu], [.net]])
        #expect(!config.compact && !config.colorTint)
    }

    @Test func moveAndRestoreIndependentModuleAcrossLaunches() throws {
        var config = Config(shot: .independent, mem: .combined)
        config.move(.shot, to: 1)
        #expect(config.menuEntries.map(\.modules) == [[.cpu], [.shot], [.mem]])
        config.setVisible(false, for: .shot)
        #expect(config.menuEntries.map(\.modules) == [[.cpu, .mem]])
        let data = try JSONEncoder().encode(config)
        var reopened = try JSONDecoder().decode(Config.self, from: data)
        reopened.setVisible(true, for: .shot)
        #expect(reopened[.shot] == .independent)
        #expect(reopened.order == [.cpu, .shot, .mem, .ssd, .net])
        reopened.move(.net, to: 0)
        reopened.setVisible(true, for: .net)
        #expect(reopened.menuEntries.first?.modules == [.net, .cpu])
    }

    @Test func incompleteOrderRestoresMissingModulesWithoutDuplicates() throws {
        let data = Data(#"{"shot":2,"cpu":2,"mem":2,"ssd":2,"net":2,"compact":true,"colorTint":true,"order":["net","net","cpu"]}"#.utf8)
        let config = try JSONDecoder().decode(Config.self, from: data)
        #expect(config.order == [.net, .cpu, .shot, .mem, .ssd])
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
