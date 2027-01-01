import Foundation
import Testing
@testable import GlintCore

@Suite struct ResourceMonitorTests {
    @Test("菜单面板和主窗口独立请求前台采样，只有需要时才读取进程带宽")
    func demand() {
        let background = MonitorDemand()
        #expect(!background.foreground && !background.processes && !background.processNetwork)
        let panel = MonitorDemand(panel: true)
        #expect(panel.foreground && panel.processes && panel.processNetwork)
        for metric in MonitorPreferences.HomeCard.allCases {
            let main = MonitorDemand(dashboard: metric)
            #expect(main.foreground)
            #expect(main.processes == (metric != .disk))
            #expect(main.processNetwork == (metric == .network))
            let both = MonitorDemand(panel: true, dashboard: metric)
            #expect(both.foreground && both.processes && both.processNetwork)
        }
    }

    @Test("进程时间按 Mach 时基换算，支持单核满载及多核并行")
    func processCPU() {
        #expect(ProcessSample.cpuUsage(ticks: 24_000_000, elapsed: 1, numerator: 125, denominator: 3) == 100)
        #expect(ProcessSample.cpuUsage(ticks: 3_000_000_000, elapsed: 2, numerator: 1, denominator: 1) == 150)
        #expect(ProcessSample.cpuUsage(ticks: 42, elapsed: 0, numerator: 1, denominator: 1) == 0)
    }

    @Test("磁盘按设备计算读写增量，挂载和卸载不产生速率尖峰")
    func diskIO() {
        var counters = DiskCounters()
        #expect(counters.sample([1: (100, 200)], at: 1) == nil)
        let added = counters.sample([1: (160, 300), 2: (9_000, 12_000)], at: 3)
        #expect(added == DiskActivity(read: 30, write: 50))
        let both = counters.sample([1: (180, 400), 2: (9_100, 12_040)], at: 4)
        #expect(both == DiskActivity(read: 120, write: 140))
        #expect(counters.sample([2: (9_100, 12_040)], at: 5) == DiskActivity(read: 0, write: 0))
        #expect(counters.sample([2: (0, 10)], at: 6) == nil)
        #expect(counters.sample([2: (1, 11)], at: 6) == nil)
        #expect(counters.sample([:], at: 7) == nil)
        #expect(counters.sample([2: (100, 300)], at: 8) == nil)
    }

    @Test("趋势按真实时间裁剪，悬停选择最近点且滑窗内各序列对齐")
    func trendWindow() {
        var history = History(capacity: 5)
        for time: Double in [0, 30, 60, 90, 91, 92] {
            history.append(cpuUser: time, cpuSystem: 2, memUsed: 60, netDown: 10, netUp: 701,
                           diskActivity: DiskActivity(read: time, write: 20),
                           sampledAt: Date(timeIntervalSinceReferenceDate: time))
        }
        #expect(history.timestamps == [30, 60, 90, 91, 92])
        let cpu = ResourceTrend(history: history, metric: .cpu, seconds: 60)
        #expect(cpu.points.map(\.time) == [60, 90, 91, 92])
        #expect(cpu.ceiling == 100)
        #expect(cpu.nearest(to: 0.25)?.first == 60)
        #expect(cpu.nearest(to: 1)?.second == 2)
        let disk = ResourceTrend(history: history, metric: .disk, seconds: 180)
        #expect(disk.points.map(\.first) == history.timestamps)
        #expect(disk.points.last?.second == 20)
        let memory = ResourceTrend(history: history, metric: .memory, seconds: 60)
        #expect(memory.points.first?.first == 60 && memory.points.first?.second == nil)
        #expect(ResourceTrend(history: history, metric: .network, seconds: 60).ceiling == 1024)
    }

    @Test("磁盘未采集时保留断点，休眠或系统时间回拨时从新基线绘图")
    func gaps() {
        var history = History()
        #expect(ResourceTrend(history: history, metric: .cpu, seconds: 60).nearest(to: 0) == nil)
        func append(_ time: Double, _ disk: DiskActivity? = nil) {
            history.append(cpuUser: 10, cpuSystem: 20, memUsed: 30, netDown: 40, netUp: 50,
                           diskActivity: disk, sampledAt: Date(timeIntervalSinceReferenceDate: time))
        }
        append(1)
        #expect(ResourceTrend(history: history, metric: .disk, seconds: 60).points.isEmpty)
        append(2, DiskActivity(read: 10, write: 20))
        append(3)
        append(4, DiskActivity(read: 10, write: 20))
        let disk = ResourceTrend(history: history, metric: .disk, seconds: 60)
        #expect(disk.nearest(to: 0.5) == nil)
        #expect(disk.ceiling == 32)
        append(70)
        #expect(ResourceTrend(history: history, metric: .cpu, seconds: 180).points.count == 1)
        append(50)
        #expect(ResourceTrend(history: history, metric: .cpu, seconds: 180).points.map(\.time) == [50])
    }
}
