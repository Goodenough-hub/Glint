import Foundation

public struct MonitorPreferences: Codable, Equatable, Sendable {
    public enum Interval: Int, Codable, CaseIterable, Sendable {
        case one = 1, three = 3, five = 5, ten = 10, thirty = 30
    }

    public enum CPU: String, Codable, Sendable {
        case usage, split

        public func text(_ load: CPULoad) -> String {
            switch self {
            case .usage: return ByteFormat.percent(load.active)
            case .split: return "\(Int(load.user.rounded())) / \(ByteFormat.percent(load.system))"
            }
        }
    }

    public enum Memory: String, Codable, Sendable {
        case percentage, used

        public func text(_ reading: MemoryReading) -> String {
            guard reading.total > 0 else { return "--" }
            switch self {
            case .percentage: return ByteFormat.percent(reading.usedRatio * 100)
            case .used: return ByteFormat.compact(Double(reading.used))
            }
        }
    }

    public enum Disk: String, Codable, Sendable {
        case percentage, available

        public func text(_ reading: DiskReading) -> String {
            guard reading.total > 0 else { return "--" }
            switch self {
            case .percentage: return ByteFormat.percent(reading.usedRatio * 100)
            case .available: return ByteFormat.compact(Double(reading.available))
            }
        }
    }

    public enum Network: String, Codable, Sendable {
        case automatic, kilobytes, megabytes

        public func rate(_ bytesPerSecond: Double, compact: Bool = false) -> String {
            if self == .automatic {
                return compact ? ByteFormat.compact(bytesPerSecond) : ByteFormat.rate(bytesPerSecond)
            }
            let bytes = bytesPerSecond.isFinite ? max(0, bytesPerSecond) : 0
            let number = ByteFormat.format(bytes / (self == .kilobytes ? 1024 : 1024 * 1024))
            let unit = self == .kilobytes ? "K" : "M"
            return compact ? number + unit : "\(number) \(unit)B/s"
        }
    }

    public enum HomeCard: String, Codable, CaseIterable, Identifiable, Sendable {
        case cpu, memory, disk, network

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .cpu: return "CPU"
            case .memory: return "物理内存"
            case .disk: return "SSD"
            case .network: return "网络"
            }
        }
    }

    public var backgroundInterval: Interval = .five
    public var cpu: CPU = .usage
    public var memory: Memory = .percentage
    public var disk: Disk = .percentage
    public var network: Network = .automatic
    public var volumeID = "/"
    public var homeCard: HomeCard = .memory

    public init() {}

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        backgroundInterval = try container.decode(Interval.self, forKey: .backgroundInterval)
        cpu = try container.decode(CPU.self, forKey: .cpu)
        memory = try container.decode(Memory.self, forKey: .memory)
        disk = try container.decode(Disk.self, forKey: .disk)
        network = try container.decode(Network.self, forKey: .network)
        volumeID = try container.decode(String.self, forKey: .volumeID)
        // 旧版配置不含该字段，缺失时回落到物理内存卡片，避免覆盖其余偏好。
        homeCard = try container.decodeIfPresent(HomeCard.self, forKey: .homeCard) ?? .memory
    }

    public func interval(foreground: Bool, lowPower: Bool) -> TimeInterval {
        if foreground { return 1 }
        let seconds = TimeInterval(backgroundInterval.rawValue)
        return lowPower ? max(10, seconds) : seconds
    }
}
