import Foundation
import Testing
@testable import GlintCore

@Suite struct ProcessTableTests {
    private let processes = [
        ProcessSample(pid: 52, name: "Editor", cpuPercent: 81, footprint: 40, netDownPerSecond: 110),
        ProcessSample(pid: 63, name: "Editor Helper", cpuPercent: 0, footprint: 300, netUpPerSecond: 270),
        ProcessSample(pid: 12, name: "编辑工具", cpuPercent: 0, footprint: 90),
        ProcessSample(pid: 71, name: "Browser", cpuPercent: 192, footprint: 40, netDownPerSecond: 220, netUpPerSecond: 80)
    ]

    @Test("主窗口保留排行以外的可读进程，面板仍只需各项前五名")
    func untruncated() {
        let samples = (1...2100).map { i in
            ProcessSample(pid: Int32(i), name: "进程 \(i)", cpuPercent: Double(i),
                          footprint: UInt64(2101 - i), netUpPerSecond: Double(i))
        }
        let snapshot = ProcessSnapshot(resources: samples)
        let cpu = ProcessTable(metric: .cpu)
        cpu.receive(snapshot)
        #expect(cpu.rows.count == 2100)
        #expect(cpu.rows.first?.pid == 2100)
        #expect(cpu.rows.last?.pid == 1)
        #expect(snapshot.network.count == 2100)
        #expect(snapshot.panel.map(\.pid) == [2100, 2099, 2098, 2097, 2096, 1, 2, 3, 4, 5])
        cpu.query = "1456"
        #expect(cpu.rows.map(\.pid) == [1456])
    }

    @Test("CPU 和内存按原始数值排序，同值按 PID 排列，支持切换列和方向")
    func sort() {
        let cpu = ProcessTable(metric: .cpu)
        let memory = ProcessTable(metric: .memory)
        let snapshot = ProcessSnapshot(resources: processes)
        cpu.receive(snapshot)
        memory.receive(snapshot)
        #expect(cpu.rows.map(\.pid) == [71, 52, 12, 63])
        #expect(memory.rows.map(\.pid) == [63, 12, 52, 71])
        cpu.sortOrder = [KeyPathComparator(\.footprint, order: .forward)]
        #expect(cpu.rows.map(\.pid) == [52, 71, 12, 63])
        memory.sortOrder = [KeyPathComparator(\.pid, order: .reverse)]
        #expect(memory.rows.map(\.pid) == [71, 63, 52, 12])
    }

    @Test("网络表只列有流量的进程，只有带宽读数的系统进程不混入 CPU 和内存")
    func bandwidth() {
        let extra = ProcessSample(pid: 91, name: "Network", cpuPercent: 0, footprint: 0, netUpPerSecond: 180)
        let snapshot = ProcessSnapshot(resources: processes, networkOnly: [extra])
        let table = ProcessTable(metric: .network)
        table.receive(snapshot)
        #expect(table.rows.map(\.pid) == [71, 63, 91, 52])
        #expect(snapshot.resources == processes)
        table.sortOrder = [KeyPathComparator(\.netDownPerSecond, order: .reverse)]
        #expect(table.rows.map(\.pid) == [71, 52, 63, 91])
        table.sortOrder = [KeyPathComparator(\.netUpPerSecond)]
        #expect(table.rows.map(\.pid) == [52, 71, 91, 63])
        table.receive(ProcessSnapshot(resources: [processes[2]]))
        #expect(table.count == 0 && table.rows.isEmpty)
    }

    @Test("搜索支持大小写、汉字与 PID，清空后恢复全表及既有排序")
    func search() {
        let table = ProcessTable(metric: .cpu)
        table.receive(ProcessSnapshot(resources: processes))
        table.query = "  eDiTor "
        #expect(table.rows.map(\.pid) == [52, 63])
        table.query = "工具"
        #expect(table.rows.map(\.pid) == [12])
        table.query = "52"
        #expect(table.rows.map(\.pid) == [52])
        table.query = "不存在"
        #expect(table.rows.isEmpty && table.count == 4)
        table.query = "  "
        #expect(table.rows.map(\.pid) == [71, 52, 12, 63])
    }

    @Test("暂停保留原采样供搜索和排序，继续后立即采用最新一次采样")
    func pause() {
        let table = ProcessTable(metric: .memory)
        table.receive(ProcessSnapshot(resources: processes))
        table.togglePause()
        table.receive(ProcessSnapshot())
        table.receive(ProcessSnapshot(resources: [processes[1]]))
        table.query = "Editor"
        table.sortOrder = [KeyPathComparator(\.pid)]
        #expect(table.paused && table.count == 4)
        #expect(table.rows.map(\.pid) == [52, 63])
        table.togglePause()
        #expect(!table.paused && table.count == 1)
        #expect(table.rows.map(\.pid) == [63])
        table.receive(ProcessSnapshot())
        #expect(table.rows.isEmpty)
    }
}
