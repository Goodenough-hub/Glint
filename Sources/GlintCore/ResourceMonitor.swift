import Foundation

/// 两个窗口共享采样器。主窗口的选择独立于菜单栏的概览卡片偏好。
public struct MonitorDemand: Equatable, Sendable {
    public let panel: Bool
    public let dashboard: MonitorPreferences.HomeCard?

    public init(panel: Bool = false, dashboard: MonitorPreferences.HomeCard? = nil) {
        self.panel = panel
        self.dashboard = dashboard
    }

    public var foreground: Bool { panel || dashboard != nil }
    public var processes: Bool { panel || (dashboard != nil && dashboard != .disk) }
    public var processNetwork: Bool { panel || dashboard == .network }
}

public struct DiskActivity: Equatable, Sendable {
    public let read: Double
    public let write: Double

    public init(read: Double, write: Double) {
        self.read = read
        self.write = write
    }
}

/// 按驱动实例分别求差再汇总，避免插拔外接盘时把历史累计值当成本次吞吐量。
public struct DiskCounters: Sendable {
    public typealias Bytes = (read: UInt64, write: UInt64)
    private var previous: [UInt64: Bytes] = [:]
    private var timestamp: TimeInterval = 0

    public init() {}

    public mutating func sample(_ devices: [UInt64: Bytes], at time: TimeInterval) -> DiskActivity? {
        defer {
            previous = devices
            timestamp = time
        }
        let elapsed = time - timestamp
        guard elapsed > 0 else { return nil }
        var read = 0.0, write = 0.0
        var matched = false
        for (id, current) in devices {
            guard let old = previous[id], current.read >= old.read, current.write >= old.write else { continue }
            matched = true
            read += Double(current.read - old.read)
            write += Double(current.write - old.write)
        }
        return matched ? DiskActivity(read: read / elapsed, write: write / elapsed) : nil
    }
}

/// 主窗口按实际采样时刻作图。后台的一个点可能相隔 30 秒，前台则约为 1 秒。
public struct ResourceTrend: Sendable {
    public struct Point: Sendable {
        public let time: TimeInterval
        public let first: Double
        public let second: Double?
    }

    public let points: [Point]
    public let start: TimeInterval
    public let end: TimeInterval
    public let ceiling: Double

    public init(history: History, metric: MonitorPreferences.HomeCard, seconds: TimeInterval) {
        let first: [Double]
        let second: [Double]?
        switch metric {
        case .cpu: (first, second) = (history.cpuUser, history.cpuSystem)
        case .memory: (first, second) = (history.memUsed, nil)
        case .disk: (first, second) = (history.diskRead, history.diskWrite)
        case .network: (first, second) = (history.netDown, history.netUp)
        }
        let times = history.timestamps
        let latest = times.last ?? 0
        var recent: [Point] = []
        for i in times.indices.reversed() {
            let time = times[i]
            // 休眠或系统时间回拨后重新起图，不跨越没有采样的时段。
            guard time >= latest - seconds else { break }
            if let next = recent.last, time > next.time || next.time - time > 35 { break }
            recent.append(Point(time: time, first: first[i], second: second?[i]))
        }
        while recent.last?.first.isFinite == false { recent.removeLast() }
        points = recent.reversed()
        end = latest
        start = min(points.first?.time ?? latest, latest - 2)
        if metric == .cpu || metric == .memory {
            ceiling = 100
        } else {
            let peak = points.reduce(0.0) { result, point in
                guard point.first.isFinite else { return result }
                return max(result, point.first, point.second ?? 0)
            }
            ceiling = pow(2, ceil(log2(max(2, peak))))
        }
    }

    public func nearest(to fraction: Double) -> Point? {
        let time = start + (end - start) * fraction
        let point = points.min { abs($0.time - time) < abs($1.time - time) }
        return point?.first.isFinite == true ? point : nil
    }
}
