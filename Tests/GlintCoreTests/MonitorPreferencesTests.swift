import Foundation
import Testing
@testable import GlintCore

@Suite struct MonitorPreferencesTests {
    @Test("菜单栏百分比取自实际读数，自动速率按数量级选择单位")
    func percentageFormats() {
        #expect(MonitorPreferences.CPU.usage.text(CPULoad(user: 12, system: 6, idle: 82)) == "18%")
        #expect(MonitorPreferences.Memory.percentage.text(MemoryReading(total: 16, used: 8)) == "50%")
        #expect(MonitorPreferences.Disk.percentage.text(DiskReading(total: 100, available: 37)) == "63%")
        #expect(MonitorPreferences.Network.automatic.rate(2.4 * 1024 * 1024, compact: true) == "2.4M")
    }

    @Test("仅在后台且低电量策略生效时将间隔提高到至少十秒")
    func samplingIntervals() {
        var settings = MonitorPreferences()
        for interval in MonitorPreferences.Interval.allCases {
            settings.backgroundInterval = interval
            let seconds = TimeInterval(interval.rawValue)
            #expect(settings.interval(foreground: true, lowPower: true) == 1)
            #expect(settings.interval(foreground: false, lowPower: false) == seconds)
            #expect(settings.interval(foreground: false, lowPower: true) == max(10, seconds))
        }
    }

    @Test("保存监控卷和非默认格式，按用户和系统顺序显示 CPU")
    func restoredFormats() throws {
        var settings = MonitorPreferences()
        settings.backgroundInterval = .thirty
        settings.cpu = .split
        settings.memory = .used
        settings.disk = .available
        settings.network = .megabytes
        settings.volumeID = UUID().uuidString
        let restored = try JSONDecoder().decode(MonitorPreferences.self, from: JSONEncoder().encode(settings))
        #expect(restored == settings)
        let gibibyte: UInt64 = 1024 * 1024 * 1024
        #expect(restored.cpu.text(CPULoad(user: 12.4, system: 5.6, idle: 82)) == "12 / 6%")
        #expect(restored.memory.text(MemoryReading(total: 16 * gibibyte, used: 8 * gibibyte)) == "8.0G")
        #expect(restored.disk.text(DiskReading(total: 512 * gibibyte, available: 186 * gibibyte)) == "186G")
    }

    @Test("外接卷的重要用途容量为零时保留实际可用空间，真正满盘仍显示 100%")
    func externalVolumeCapacity() {
        let external = DiskReading(name: "USB", capacity: 100, free: 70, important: 0)
        #expect(MonitorPreferences.Disk.percentage.text(external) == "30%")
        let full = DiskReading(name: "USB", capacity: 100, free: 0, important: 0)
        #expect(MonitorPreferences.Disk.percentage.text(full) == "100%")
        let startup = DiskReading(name: "Mac", capacity: 100, free: 40, important: 52)
        #expect(startup.available == 52)
    }

    @Test("区分缺失读数和容量为零的有效读数")
    func unavailableReadings() {
        #expect(MonitorPreferences.Memory.percentage.text(MemoryReading()) == "--")
        #expect(MonitorPreferences.Memory.used.text(MemoryReading()) == "--")
        #expect(MonitorPreferences.Disk.percentage.text(DiskReading()) == "--")
        #expect(MonitorPreferences.Disk.available.text(DiskReading()) == "--")
        let full = DiskReading(total: 100, available: 0)
        #expect(MonitorPreferences.Disk.percentage.text(full) == "100%")
        #expect(MonitorPreferences.Disk.available.text(full) == "0B")
    }

    @Test("固定单位按 1024 换算，保留大速率，菜单栏简写与面板一致")
    func networkRates() {
        let kb = MonitorPreferences.Network.kilobytes
        let mb = MonitorPreferences.Network.megabytes
        #expect(kb.rate(2.4 * 1024 * 1024, compact: true) == "2458K")
        #expect(kb.rate(1024 * 1024 * 1024) == "1048576 KB/s")
        #expect(mb.rate(86 * 1024, compact: true) == "0.1M")
        #expect(mb.rate(86 * 1024) == "0.1 MB/s")
        #expect(MonitorPreferences.Network.automatic.rate(0) == "0 B/s")
    }

    @Test("概览底部卡片支持四类配置，兼容缺少该字段的旧版配置")
    func homeCardDecodingAndRoundTrip() throws {
        #expect(MonitorPreferences.HomeCard.allCases == [.cpu, .memory, .disk, .network])
        #expect(MonitorPreferences.HomeCard.allCases.map(\.title) == ["CPU", "物理内存", "SSD", "网络"])

        let legacy = #"{"backgroundInterval":5,"cpu":"usage","memory":"percentage","disk":"percentage","network":"automatic","volumeID":"/"}"#
        let decodedLegacy = try JSONDecoder().decode(MonitorPreferences.self, from: Data(legacy.utf8))
        #expect(decodedLegacy.homeCard == .memory)

        for card in MonitorPreferences.HomeCard.allCases {
            var settings = MonitorPreferences()
            settings.homeCard = card
            let restored = try JSONDecoder().decode(MonitorPreferences.self, from: JSONEncoder().encode(settings))
            #expect(restored.homeCard == card)
        }
    }
}
