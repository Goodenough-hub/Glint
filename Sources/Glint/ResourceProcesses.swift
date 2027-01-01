import AppKit
import GlintCore
import SwiftUI

struct ResourceProcesses: View {
    let snapshot: ProcessSnapshot
    let metric: ResourceMetric
    let unit: MonitorPreferences.Network
    @StateObject private var table: ProcessTable

    init(snapshot: ProcessSnapshot, metric: ResourceMetric, unit: MonitorPreferences.Network) {
        self.snapshot = snapshot
        self.metric = metric
        self.unit = unit
        _table = StateObject(wrappedValue: ProcessTable(metric: metric))
    }

    var body: some View {
        PlainCard(padding: 0) {
            VStack(spacing: 0) {
                toolbar.padding(.horizontal, 14).padding(.vertical, 10)
                Divider()
                processRows
                    // 空表与非空表分开创建，避免 AppKit 在布局中一次性插入数百行。
                    .id(table.rows.isEmpty)
                    .transaction { $0.animation = nil }
                    .tableStyle(.inset(alternatesRowBackgrounds: true))
                    .scrollContentBackground(.hidden)
                    .environment(\.defaultMinListRowHeight, 26)
                    .font(.system(size: 12.5)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
                    .overlay {
                        if table.rows.isEmpty {
                            Text(emptyText).font(.system(size: 12)).foregroundStyle(Theme.sub)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            }
        }
        .onChange(of: snapshot, initial: true) { _, next in
            table.receive(next)
        }
    }

    @TableColumnBuilder<ProcessSample, KeyPathComparator<ProcessSample>>
    private var identityColumns: some TableColumnContent<ProcessSample, KeyPathComparator<ProcessSample>> {
        TableColumn("进程名称", value: \.name) { process in
            HStack(spacing: 7) {
                ProcessIcon(process: process)
                Text(process.name).lineLimit(1).truncationMode(.middle)
            }.help(process.name)
        }.width(min: 112, ideal: metric == .network ? 137 : 204)
        TableColumn("PID", value: \.pid) { process in
            Text(String(process.pid)).foregroundStyle(Theme.sub)
        }.width(min: 46, ideal: 52, max: 66)
    }

    @ViewBuilder private var processRows: some View {
        if metric == .network {
            Table(table.rows, sortOrder: $table.sortOrder) {
                identityColumns
                TableColumn("下载", value: \.netDownPerSecond) { process in
                    Text(unit.rate(process.netDownPerSecond))
                }.width(min: 72, ideal: 82)
                TableColumn("上传", value: \.netUpPerSecond) { process in
                    Text(unit.rate(process.netUpPerSecond))
                }.width(min: 72, ideal: 82)
                TableColumn("合计", value: \.netTotalPerSecond) { process in
                    Text(unit.rate(process.netTotalPerSecond)).fontWeight(.medium)
                }.width(min: 72, ideal: 82)
            }
        } else {
            Table(table.rows, sortOrder: $table.sortOrder) {
                identityColumns
                TableColumn("CPU", value: \.cpuPercent) { process in
                    Text(String(format: "%.1f%%", process.cpuPercent))
                        .fontWeight(metric == .cpu ? .semibold : .regular)
                }.width(min: 72, ideal: 82)
                TableColumn("物理内存", value: \.footprint) { process in
                    Text(ByteFormat.string(Double(process.footprint)))
                        .fontWeight(metric == .memory ? .semibold : .regular)
                }.width(min: 80, ideal: 98)
            }
        }
    }

    private var toolbar: some View {
        HStack(spacing: 9) {
            Text(metric == .network ? "活跃进程" : "进程列表")
                .font(.system(size: 14, weight: .semibold))
                .help(metric == .network ? "统计所有外部接口当前有流量的进程" : "单核满载为 100%，内存按物理内存足迹统计")
            Text(table.rows.count == table.count ? "\(table.count)" : "\(table.rows.count) / \(table.count)")
                .font(.system(size: 12)).monospacedDigit().foregroundStyle(Theme.sub)
            Spacer(minLength: 0)
            search
            Button(action: table.togglePause) {
                Label(table.paused ? "继续刷新" : "暂停刷新",
                      systemImage: table.paused ? "play.fill" : "pause.fill")
                    .foregroundStyle(table.paused ? Theme.key : Theme.front)
            }
            .controlSize(.small)
            .disabled(table.count == 0 && !table.paused)
            .help("只暂停进程列表，顶部曲线继续更新")
        }.lineLimit(1)
    }

    private var search: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.sub)
            TextField("搜索进程名称或 PID", text: $table.query)
                .textFieldStyle(.plain)
            if !table.query.isEmpty {
                Button { table.query = "" } label: {
                    Label("清除搜索", systemImage: "xmark.circle.fill").labelStyle(.iconOnly)
                }.buttonStyle(.plain).foregroundStyle(Theme.sub)
            }
        }
        .font(.system(size: 12)).padding(.horizontal, 8).frame(width: 200, height: 26)
        .background(Theme.field, in: RoundedRectangle(cornerRadius: 7))
    }

    private var emptyText: String {
        if table.count > 0 { return "没有匹配的进程" }
        if metric == .network && !snapshot.resources.isEmpty { return "当前没有占用带宽的进程" }
        return "等待进程采样…"
    }
}

private struct ProcessIcon: View {
    let process: ProcessSample
    private static let icons: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 256
        return cache
    }()

    var body: some View {
        Image(nsImage: icon).resizable().scaledToFit().frame(width: 17, height: 17)
            .foregroundStyle(Theme.sub).accessibilityHidden(true)
    }

    // 仅为表格可见行取图标。用启动时间区分被系统重复分配的 PID。
    private var icon: NSImage {
        let key = "\(process.pid):\(process.startTime ?? 0):\(process.name)" as NSString
        if let cached = Self.icons.object(forKey: key) { return cached }
        let image = NSRunningApplication(processIdentifier: process.pid)?.icon
            ?? enclosingAppIcon()
            ?? NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil)
            ?? NSImage()
        Self.icons.setObject(image, forKey: key)
        return image
    }

    private func enclosingAppIcon() -> NSImage? {
        var path = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = path.withUnsafeMutableBytes { proc_pidpath(process.pid, $0.baseAddress, UInt32($0.count)) }
        guard length > 0 else { return nil }
        let executable = String(cString: path)
        guard let suffix = executable.range(of: ".app/") else { return nil }
        return NSWorkspace.shared.icon(forFile: String(executable[..<suffix.upperBound]))
    }
}
