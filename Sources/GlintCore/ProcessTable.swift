import Combine
import Foundation

/// 主窗口保留全部可读进程。面板只接收各项排行的并集，避免随每次快照重排整张表。
public struct ProcessSnapshot: Equatable, Sendable {
    public let resources: [ProcessSample]
    public let network: [ProcessSample]
    public let panel: [ProcessSample]

    public init(resources: [ProcessSample] = [], networkOnly: [ProcessSample] = []) {
        self.resources = resources
        network = (resources + networkOnly).filter { $0.netTotalPerSecond > 0 }

        let cpu = ProcessSample.topByCPU(resources, limit: 5)
        let memory = ProcessSample.topByFootprint(resources, limit: 5)
        let bandwidth = ProcessSample.topByNetwork(network, limit: 5)
        var seen = Set<Int32>()
        panel = (cpu + memory + bandwidth).filter { seen.insert($0.pid).inserted }
    }
}

/// 每个资源页独立的表格状态。暂停只冻结展示数据，搜索和排序仍可用。
public final class ProcessTable: ObservableObject {
    public typealias Order = [KeyPathComparator<ProcessSample>]

    @Published public var query = "" {
        didSet { rebuild() }
    }
    @Published public var sortOrder: Order {
        didSet { rebuild() }
    }
    @Published public private(set) var rows: [ProcessSample] = []
    @Published public private(set) var paused = false
    public var count: Int { displayed.count }

    private let metric: MonitorPreferences.HomeCard
    private var latest: [ProcessSample] = []
    private var displayed: [ProcessSample] = []

    public init(metric: MonitorPreferences.HomeCard) {
        self.metric = metric
        switch metric {
        case .cpu: sortOrder = [KeyPathComparator(\.cpuPercent, order: .reverse)]
        case .memory: sortOrder = [KeyPathComparator(\.footprint, order: .reverse)]
        case .network: sortOrder = [KeyPathComparator(\.netTotalPerSecond, order: .reverse)]
        case .disk: sortOrder = []
        }
    }

    public func receive(_ snapshot: ProcessSnapshot) {
        latest = metric == .network ? snapshot.network : snapshot.resources
        if !paused { presentLatest() }
    }

    public func togglePause() {
        paused.toggle()
        if !paused { presentLatest() }
    }

    private func presentLatest() {
        displayed = latest
        rebuild()
    }

    private func rebuild() {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = term.isEmpty ? displayed : displayed.filter {
            $0.name.localizedCaseInsensitiveContains(term) || String($0.pid).contains(term)
        }
        // 同名进程、空闲进程很多，最后按 PID 排序，避免同值行随采样顺序跳动。
        rows = filtered.sorted(using: sortOrder + [KeyPathComparator(\.pid)])
    }
}
