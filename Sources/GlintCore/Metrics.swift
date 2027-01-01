import Foundation

public struct CPUTicks: Equatable, Sendable {
    public var user: UInt64
    public var system: UInt64
    public var idle: UInt64
    public var nice: UInt64

    public init(user: UInt64, system: UInt64, idle: UInt64, nice: UInt64 = 0) {
        self.user = user
        self.system = system
        self.idle = idle
        self.nice = nice
    }

    public var total: UInt64 {
        user &+ system &+ idle &+ nice
    }

    public func delta(from previous: CPUTicks) -> CPULoad? {
        guard total >= previous.total else { return nil }
        let du = Double(user >= previous.user ? user - previous.user : 0)
            + Double(nice >= previous.nice ? nice - previous.nice : 0)
        let ds = Double(system >= previous.system ? system - previous.system : 0)
        let di = Double(idle >= previous.idle ? idle - previous.idle : 0)
        let sum = du + ds + di
        guard sum > 0 else { return nil }
        return CPULoad(user: du / sum * 100, system: ds / sum * 100, idle: di / sum * 100)
    }
}

public struct CPULoad: Equatable, Sendable {
    public let user: Double
    public let system: Double
    public let idle: Double

    public init(user: Double, system: Double, idle: Double) {
        self.user = max(0, min(100, user))
        self.system = max(0, min(100, system))
        self.idle = max(0, min(100, idle))
    }

    public var active: Double {
        max(0, min(100, 100 - idle))
    }

    public static let zero = CPULoad(user: 0, system: 0, idle: 100)
}

public struct MemoryReading: Equatable, Sendable {
    public var total: UInt64
    public var used: UInt64
    public var app: UInt64
    public var wired: UInt64
    public var compressed: UInt64
    public var cached: UInt64
    public var swapUsed: UInt64
    public var swapTotal: UInt64
    public var pressureLevel: Int

    public init(
        total: UInt64 = 0,
        used: UInt64 = 0,
        app: UInt64 = 0,
        wired: UInt64 = 0,
        compressed: UInt64 = 0,
        cached: UInt64 = 0,
        swapUsed: UInt64 = 0,
        swapTotal: UInt64 = 0,
        pressureLevel: Int = 1
    ) {
        self.total = total
        self.used = used
        self.app = app
        self.wired = wired
        self.compressed = compressed
        self.cached = cached
        self.swapUsed = swapUsed
        self.swapTotal = swapTotal
        self.pressureLevel = pressureLevel
    }

    /// 1 = 正常，2 = 警告，4 = 严重（其他值按正常处理）。
    public var isWarning: Bool { pressureLevel >= 2 }
    public var isCritical: Bool { pressureLevel >= 4 }
    public var pressureTitle: String {
        if isCritical { return "严重" }
        if isWarning { return "警告" }
        return "正常"
    }
    public var usedRatio: Double {
        total > 0 ? min(1, Double(used) / Double(total)) : 0
    }
    public var available: UInt64 { total > used ? total - used : 0 }
}

public struct DiskReading: Equatable, Sendable {
    public var name: String
    public var total: UInt64
    public var available: UInt64

    public init(name: String = "", total: UInt64 = 0, available: UInt64 = 0) {
        self.name = name
        self.total = total
        self.available = available
    }

    public init(name: String, capacity: Int, free: Int?, important: Int64?) {
        // 部分外接卷的重要用途容量返回 0，即使文件系统仍有可用空间。
        let bytes = max(Int64(free ?? -1), important ?? -1)
        guard capacity > 0, bytes >= 0 else {
            self.init()
            return
        }
        let total = UInt64(capacity)
        self.init(name: name, total: total, available: min(total, UInt64(bytes)))
    }

    public var used: UInt64 { total > available ? total - available : 0 }
    public var usedRatio: Double {
        total > 0 ? min(1, Double(used) / Double(total)) : 0
    }
}

public struct NetworkReading: Equatable, Sendable {
    public var interface: String
    public var ipv4: String
    public var downPerSecond: Double
    public var upPerSecond: Double
    public var totalDown: UInt64
    public var totalUp: UInt64

    public init(
        interface: String = "",
        ipv4: String = "",
        downPerSecond: Double = 0,
        upPerSecond: Double = 0,
        totalDown: UInt64 = 0,
        totalUp: UInt64 = 0
    ) {
        self.interface = interface
        self.ipv4 = ipv4
        self.downPerSecond = downPerSecond
        self.upPerSecond = upPerSecond
        self.totalDown = totalDown
        self.totalUp = totalUp
    }
}

public struct ProcessSample: Equatable, Sendable, Identifiable {
    public var pid: Int32
    public let startTime: UInt64?
    public var name: String
    public var cpuPercent: Double
    public var footprint: UInt64
    public var netDownPerSecond: Double
    public var netUpPerSecond: Double

    public var id: Int32 { pid }
    public var netTotalPerSecond: Double { netDownPerSecond + netUpPerSecond }

    public init(
        pid: Int32,
        name: String,
        cpuPercent: Double,
        footprint: UInt64,
        netDownPerSecond: Double = 0,
        netUpPerSecond: Double = 0,
        startTime: UInt64? = nil
    ) {
        self.pid = pid
        self.startTime = startTime
        self.name = name
        self.cpuPercent = cpuPercent
        self.footprint = footprint
        self.netDownPerSecond = max(0, netDownPerSecond.isFinite ? netDownPerSecond : 0)
        self.netUpPerSecond = max(0, netUpPerSecond.isFinite ? netUpPerSecond : 0)
    }

    /// proc_pid_rusage 的时间单位为 Mach tick。多线程进程可以超过单核的 100%。
    public static func cpuUsage(ticks: UInt64, elapsed: TimeInterval, numerator: UInt32, denominator: UInt32) -> Double {
        guard elapsed > 0, denominator > 0 else { return 0 }
        let nanoseconds = Double(ticks) * Double(numerator) / Double(denominator)
        return nanoseconds / (elapsed * 1_000_000_000) * 100
    }

    public static func topByCPU(_ samples: [Self], limit: Int) -> ArraySlice<Self> {
        samples.sorted {
            if $0.cpuPercent != $1.cpuPercent { return $0.cpuPercent > $1.cpuPercent }
            return $0.pid < $1.pid
        }.prefix(limit)
    }

    public static func topByFootprint(_ samples: [Self], limit: Int) -> ArraySlice<Self> {
        samples.sorted {
            if $0.footprint != $1.footprint { return $0.footprint > $1.footprint }
            return $0.pid < $1.pid
        }.prefix(limit)
    }

    public static func topByNetwork(_ samples: [Self], limit: Int) -> ArraySlice<Self> {
        samples
            .filter { $0.netTotalPerSecond > 0 }
            .sorted {
                if $0.netTotalPerSecond != $1.netTotalPerSecond { return $0.netTotalPerSecond > $1.netTotalPerSecond }
                if $0.netDownPerSecond != $1.netDownPerSecond { return $0.netDownPerSecond > $1.netDownPerSecond }
                return $0.pid < $1.pid
            }
            .prefix(limit)
    }
}

public enum ProcessNetworkCounter {
    public struct Entry: Equatable, Sendable {
        public var name: String
        public var down: UInt64
        public var up: UInt64
        public var start: UInt64?

        public init(name: String, down: UInt64, up: UInt64, start: UInt64? = nil) {
            self.name = name
            self.down = down
            self.up = up
            self.start = start
        }
    }

    public struct Rate: Equatable, Sendable {
        public var name: String
        public var downPerSecond: Double
        public var upPerSecond: Double

        public init(name: String, downPerSecond: Double, upPerSecond: Double) {
            self.name = name
            self.downPerSecond = downPerSecond
            self.upPerSecond = upPerSecond
        }
    }

    /// 解析 `nettop -P -L 1 -s 1 -x -n -t external -J bytes_in,bytes_out` 的 CSV 输出。
    public static func parse(csv: String) -> [Int32: Entry] {
        var result: [Int32: Entry] = [:]
        for rawLine in csv.split(whereSeparator: \.isNewline) {
            var line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.hasPrefix(",") { continue }
            if line.hasSuffix(",") { line.removeLast() }
            let fields = line.split(separator: ",", omittingEmptySubsequences: false)
            guard fields.count >= 3,
                  let down = UInt64(fields[fields.count - 2]),
                  let up = UInt64(fields[fields.count - 1]) else { continue }
            let label = fields.dropLast(2).joined(separator: ",")
            guard let dot = label.lastIndex(of: "."),
                  let pid = Int32(label[label.index(after: dot)...]), pid > 0 else { continue }
            let name = String(label[..<dot])
            guard !name.isEmpty else { continue }
            if var existing = result[pid] {
                existing.down &+= down
                existing.up &+= up
                result[pid] = existing
            } else {
                result[pid] = Entry(name: name, down: down, up: up)
            }
        }
        return result
    }

    public static func rates(
        current: [Int32: Entry],
        previous: [Int32: Entry],
        elapsed: TimeInterval
    ) -> [Int32: Rate] {
        guard elapsed > 0 else { return [:] }
        var result: [Int32: Rate] = [:]
        for (pid, cur) in current {
            guard let prev = previous[pid] else { continue }
            // 优先比较进程启动时间；拿不到启动时间（如系统守护进程）时退回核对进程名前缀防 PID 复用。
            let sameProcess: Bool
            if let curStart = cur.start, let prevStart = prev.start {
                sameProcess = curStart == prevStart
            } else {
                sameProcess = cur.name == prev.name
            }
            guard sameProcess, cur.down >= prev.down, cur.up >= prev.up else { continue }
            result[pid] = Rate(
                name: cur.name,
                downPerSecond: Double(cur.down - prev.down) / elapsed,
                upPerSecond: Double(cur.up - prev.up) / elapsed
            )
        }
        return result
    }
}

public struct MetricSnapshot: Equatable, Sendable {
    public var cpu: CPULoad
    public var perCore: [CPULoad]
    public var cpuName: String
    public var coreCount: Int
    public var loadAverage: (Double, Double, Double)
    public var uptime: TimeInterval
    public var memory: MemoryReading
    public var disk: DiskReading
    public var diskActivity: DiskActivity?
    public var network: NetworkReading
    public var sampledAt: Date

    public init(
        cpu: CPULoad = .zero,
        perCore: [CPULoad] = [],
        cpuName: String = "",
        coreCount: Int = 0,
        loadAverage: (Double, Double, Double) = (0, 0, 0),
        uptime: TimeInterval = 0,
        memory: MemoryReading = MemoryReading(),
        disk: DiskReading = DiskReading(),
        diskActivity: DiskActivity? = nil,
        network: NetworkReading = NetworkReading(),
        sampledAt: Date = Date()
    ) {
        self.cpu = cpu
        self.perCore = perCore
        self.cpuName = cpuName
        self.coreCount = coreCount
        self.loadAverage = loadAverage
        self.uptime = uptime
        self.memory = memory
        self.disk = disk
        self.diskActivity = diskActivity
        self.network = network
        self.sampledAt = sampledAt
    }

    public static func == (lhs: MetricSnapshot, rhs: MetricSnapshot) -> Bool {
        lhs.cpu == rhs.cpu
            && lhs.perCore == rhs.perCore
            && lhs.cpuName == rhs.cpuName
            && lhs.coreCount == rhs.coreCount
            && lhs.loadAverage.0 == rhs.loadAverage.0
            && lhs.loadAverage.1 == rhs.loadAverage.1
            && lhs.loadAverage.2 == rhs.loadAverage.2
            && lhs.uptime == rhs.uptime
            && lhs.memory == rhs.memory
            && lhs.disk == rhs.disk
            && lhs.diskActivity == rhs.diskActivity
            && lhs.network == rhs.network
            && lhs.sampledAt == rhs.sampledAt
    }
}

public struct History: Sendable {
    public let capacity: Int
    public private(set) var cpuUser: [Double] = []
    public private(set) var cpuSystem: [Double] = []
    public private(set) var memUsed: [Double] = []
    public private(set) var netDown: [Double] = []
    public private(set) var netUp: [Double] = []
    public private(set) var diskRead: [Double] = []
    public private(set) var diskWrite: [Double] = []
    public private(set) var timestamps: [TimeInterval] = []

    public init(capacity: Int = 180) {
        self.capacity = max(1, capacity)
    }

    public mutating func append(
        cpuUser: Double,
        cpuSystem: Double,
        memUsed: Double,
        netDown: Double,
        netUp: Double,
        diskActivity: DiskActivity? = nil,
        sampledAt: Date = Date()
    ) {
        Self.push(&timestamps, sampledAt.timeIntervalSinceReferenceDate, capacity: capacity)
        Self.push(&diskRead, diskActivity?.read, capacity: capacity)
        Self.push(&diskWrite, diskActivity?.write, capacity: capacity)
        Self.push(&self.cpuUser, cpuUser, capacity: capacity)
        Self.push(&self.cpuSystem, cpuSystem, capacity: capacity)
        Self.push(&self.memUsed, memUsed, capacity: capacity)
        Self.push(&self.netDown, netDown, capacity: capacity)
        Self.push(&self.netUp, netUp, capacity: capacity)
    }

    public mutating func appendGap() {
        append(cpuUser: .nan, cpuSystem: .nan, memUsed: .nan, netDown: .nan, netUp: .nan)
    }

    private static func push(_ values: inout [Double], _ value: Double?, capacity: Int) {
        if let value {
            values.append(value)
        } else {
            values.append(.nan)
        }
        if values.count > capacity {
            values.removeFirst(values.count - capacity)
        }
    }
}

public enum ByteFormat {
    private static let units = ["B", "KB", "MB", "GB", "TB", "PB"]

    public static func parts(_ bytes: Double, perSecond: Bool = false) -> (number: String, unit: String) {
        let value = max(0, bytes.isFinite ? bytes : 0)
        if value < 1 {
            return ("0", perSecond ? "B/s" : "B")
        }
        var scaled = value
        var index = 0
        while scaled >= 1024 && index < units.count - 1 {
            scaled /= 1024
            index += 1
        }
        let number = format(scaled)
        let unit = units[index] + (perSecond ? "/s" : "")
        return (number, unit)
    }

    public static func compact(_ bytes: Double, perSecond: Bool = false) -> String {
        let p = parts(bytes, perSecond: perSecond)
        var shortUnit = p.unit
        if shortUnit.hasSuffix("/s") {
            shortUnit.removeLast(2)
        }
        if shortUnit.count == 2 && shortUnit.hasSuffix("B") {
            shortUnit.removeLast()
        }
        return p.number + shortUnit
    }

    public static func string(_ bytes: Double) -> String {
        let p = parts(bytes)
        return "\(p.number) \(p.unit)"
    }

    public static func rate(_ bytesPerSecond: Double) -> String {
        let p = parts(bytesPerSecond, perSecond: true)
        return "\(p.number) \(p.unit)"
    }

    public static func percent(_ value: Double) -> String {
        let clamped = max(0, min(100, value))
        return "\(Int(clamped.rounded()))%"
    }

    static func format(_ value: Double) -> String {
        if value >= 100 {
            return String(format: "%.0f", locale: Locale(identifier: "en_US_POSIX"), value)
        }
        return String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), value)
    }
}

public enum DurationFormat {
    public static func uptime(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        let days = total / 86_400
        let hours = (total % 86_400) / 3600
        let minutes = (total % 3600) / 60
        if days > 0 {
            return String(format: "%d 天 %02d:%02d", days, hours, minutes)
        }
        if hours > 0 {
            return String(format: "%d 小时 %02d 分", hours, minutes)
        }
        return "\(minutes) 分钟"
    }

    private static let clockFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .autoupdatingCurrent
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    public static func clock(_ date: Date) -> String {
        clockFormatter.string(from: date)
    }
}
