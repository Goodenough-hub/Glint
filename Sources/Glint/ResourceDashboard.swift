import GlintCore
import SwiftUI

typealias ResourceMetric = MonitorPreferences.HomeCard

extension ResourceMetric {
    var accent: Color {
        switch self {
        case .cpu: Theme.usr
        case .memory: Theme.purple
        case .disk: Theme.ok
        case .network: Color.glint(light: 0x087C9E, dark: 0x55D7EE)
        }
    }

    var symbol: String {
        switch self {
        case .cpu: "cpu"
        case .memory: "memorychip"
        case .disk: "internaldrive"
        case .network: "network"
        }
    }

    var label: String {
        switch self {
        case .cpu: "CPU"
        case .memory: "内存"
        case .disk: "存储"
        case .network: "网络"
        }
    }
}

struct ResourceTimestamp: View {
    @ObservedObject var state: AppState

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(state.hasSample ? Theme.ok : Theme.sub).frame(width: 7, height: 7)
            Text(state.hasSample ? "采样 " + DurationFormat.clock(state.snapshot.sampledAt) : "等待采样…")
                .font(.system(size: 12)).monospacedDigit().foregroundStyle(Theme.sub)
        }
    }
}

struct ResourceTabs: View {
    @ObservedObject var state: AppState
    @Binding var selection: ResourceMetric

    var body: some View {
        HStack(spacing: 10) {
            ForEach(ResourceMetric.allCases) { metric in
                tab(metric)
            }
        }
    }

    private func tab(_ metric: ResourceMetric) -> some View {
        let selected = metric == selection
        let color = metric.accent
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        let (value, detail) = summary(metric)
        return HoverButton(action: { selection = metric },
                           baseBackground: selected ? color.opacity(0.065) : .clear,
                           hoverBackground: color.opacity(0.1), cornerRadius: 12) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    SymbolIcon(name: metric.symbol, size: 15).foregroundStyle(color)
                    Text(metric.label).font(.system(size: 13, weight: .semibold))
                    Spacer(minLength: 2)
                    if selected { SymbolIcon(name: "checkmark.circle.fill", size: 13).foregroundStyle(color) }
                }
                Text(value).font(.system(size: 23, weight: .semibold, design: .rounded))
                    .frame(height: 28)
                Text(detail).font(.system(size: 12)).foregroundStyle(Theme.sub)
            }
            .lineLimit(1).minimumScaleFactor(0.68).monospacedDigit()
            .padding(.horizontal, 13).padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.card, in: shape)
        .overlay(shape.strokeBorder(selected ? color : Theme.line, lineWidth: selected ? 1.5 : 1))
        .accessibilityLabel(metric.label)
        .accessibilityValue("\(value)，\(detail)")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help("查看\(metric.label)详情")
    }

    private func summary(_ metric: ResourceMetric) -> (String, String) {
        guard state.hasSample else { return ("—", "等待采样…") }
        let snap = state.snapshot
        switch metric {
        case .cpu:
            return (ByteFormat.percent(snap.cpu.active), "\(snap.coreCount) 核 · \(state.shortCPUName)")
        case .memory:
            let mem = snap.memory
            guard mem.total > 0 else { return ("—", "内存不可用") }
            return (ByteFormat.percent(mem.usedRatio * 100), "\(bytes(mem.used)) / \(bytes(mem.total))")
        case .disk:
            let disk = snap.disk
            guard disk.total > 0 else { return ("—", "监控卷不可用") }
            return (ByteFormat.percent(disk.usedRatio * 100), "可用 \(bytes(disk.available))")
        case .network:
            let net = snap.network
            guard !net.interface.isEmpty else { return ("—", "无活动接口") }
            let unit = state.preferences.monitor.network
            return ("↓ \(unit.rate(net.downPerSecond))", "↑ \(unit.rate(net.upPerSecond))")
        }
    }
}

struct ResourceDetail: View {
    @ObservedObject var state: AppState
    let metric: ResourceMetric

    private var snapshot: MetricSnapshot { state.snapshot }
    private var unit: MonitorPreferences.Network { state.preferences.monitor.network }

    var body: some View {
        GeometryReader { proxy in
            detail(plotHeight: min(100, max(50, (proxy.size.height - 400) / 3)))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }

    private func detail(plotHeight: CGFloat) -> some View {
        VStack(spacing: 12) {
            if !state.hasSample {
                unavailable("正在获取本机数据…")
            } else if metric == .network && snapshot.network.interface.isEmpty {
                unavailable("无活动网络接口")
            } else if metric == .memory && snapshot.memory.total == 0 {
                unavailable("暂时无法读取内存数据")
            } else {
                PlainCard(padding: 14) {
                    VStack(spacing: 10) {
                        ResourceChart(history: state.history, metric: metric, unit: unit, plotHeight: plotHeight)
                        Divider()
                        switch metric {
                        case .cpu: cpu
                        case .memory: memory
                        case .disk: volume
                        case .network: network
                        }
                    }
                }.fixedSize(horizontal: false, vertical: true)
                if metric == .disk {
                    if snapshot.disk.total > 0 { LargeFiles(state: state) }
                } else {
                    ResourceProcesses(snapshot: state.processSnapshot, metric: metric, unit: unit)
                }
            }
        }
    }

    private func unavailable(_ message: String) -> some View {
        Text(message).foregroundStyle(Theme.sub).frame(maxWidth: .infinity).padding(.vertical, 40)
    }

    private var cpu: some View {
        let load = snapshot.loadAverage
        return VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(snapshot.cpuName.isEmpty ? "本机 CPU" : snapshot.cpuName).fontWeight(.semibold)
                Spacer()
                Text(String(format: "平均负载  %.2f  /  %.2f  /  %.2f", load.0, load.1, load.2))
                    .help("过去 1、5、15 分钟的平均负载")
                Text("运行 " + DurationFormat.uptime(snapshot.uptime)).padding(.leading, 8)
            }
            .font(.system(size: 12)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
            if !snapshot.perCore.isEmpty {
                let count = snapshot.perCore.count
                let rows = (count + 7) / 8
                let columns = (count + rows - 1) / rows
                let grid = LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: columns), spacing: 9) {
                    ForEach(Array(snapshot.perCore.enumerated()), id: \.offset) { index, core in
                        VStack(spacing: 4) {
                            HStack(spacing: 2) {
                                Text(columns <= 6 ? "核心 \(index + 1)" : "#\(index + 1)").foregroundStyle(Theme.sub)
                                Spacer(minLength: 0)
                                Text(ByteFormat.percent(core.active)).fontWeight(.medium)
                            }
                            .monospacedDigit().font(.system(size: 11)).lineLimit(1).minimumScaleFactor(0.75)
                            StackBar(segments: [
                                .init(fraction: core.user / 100, color: Theme.usr),
                                .init(fraction: core.system / 100, color: Theme.sys)
                            ], height: 5)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("核心 \(index + 1) 使用率 \(ByteFormat.percent(core.active))")
                        .help("核心 \(index + 1) · 用户 \(ByteFormat.percent(core.user)) · 系统 \(ByteFormat.percent(core.system))")
                    }
                }
                if rows > 2 {
                    ScrollView { grid }.frame(height: 54)
                } else {
                    grid
                }
            }
        }
    }

    private var memory: some View {
        let mem = snapshot.memory
        let pressure = mem.isCritical ? Theme.sys : mem.isWarning ? Theme.warn : Theme.ok
        let total = Double(mem.total)
        return VStack(spacing: 11) {
            StackBar(segments: [
                .init(fraction: Double(mem.app) / total, color: Theme.usr),
                .init(fraction: Double(mem.wired) / total, color: Theme.warn),
                .init(fraction: Double(mem.compressed) / total, color: Theme.purple)
            ], height: 9)
            HStack {
                stat("App 内存", bytes(mem.app), dot: Theme.usr)
                stat("联动内存", bytes(mem.wired), dot: Theme.warn)
                stat("压缩内存", bytes(mem.compressed), dot: Theme.purple)
                stat("缓存文件", bytes(mem.cached))
                stat("交换已用", bytes(mem.swapUsed))
                stat("内存压力", mem.pressureTitle, dot: pressure)
            }
        }
    }

    @ViewBuilder private var volume: some View {
        let disk = snapshot.disk
        if disk.total == 0 {
            Text("监控卷不可用，请检查连接或在「监控设置」中切换卷。")
                .foregroundStyle(Theme.sub).padding(.vertical, 12)
        } else {
            VStack(spacing: 10) {
                HStack {
                    stat("监控卷", disk.name)
                    stat("已用", bytes(disk.used))
                    stat("可用", bytes(disk.available))
                    stat("总容量", bytes(disk.total))
                }
                StackBar(segments: [.init(fraction: disk.usedRatio, color: metric.accent)], height: 9)
            }.help("所选卷容量每分钟刷新，读写速率按整机统计。")
        }
    }

    private var network: some View {
        let net = snapshot.network
        return HStack {
            stat("网络接口", net.interface)
            stat("本机 IPv4", net.ipv4.isEmpty ? "—" : net.ipv4)
            stat("累计下载", bytes(net.totalDown))
            stat("累计上传", bytes(net.totalUp))
        }
    }

    private func stat(_ title: String, _ value: String, dot: Color? = nil) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                if let dot { Circle().fill(dot).frame(width: 7, height: 7) }
                Text(title).foregroundStyle(Theme.sub).font(.system(size: 12))
            }
            Text(value).monospacedDigit().font(.system(size: 14, weight: .semibold)).help(value).textSelection(.enabled)
        }
        .lineLimit(1).minimumScaleFactor(0.75)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private func bytes(_ count: UInt64) -> String { ByteFormat.string(Double(count)) }

private final class FileListOptions: ObservableObject {
    @Published var limit = DiskFileScanner.dashboardLimits[0]
}

private struct LargeFiles: View {
    @ObservedObject var state: AppState
    @StateObject private var options = FileListOptions()

    var body: some View {
        PlainCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Text("卷内大文件").font(.system(size: 14, weight: .semibold))
                    Picker("显示数量", selection: $options.limit) {
                        ForEach(DiskFileScanner.dashboardLimits, id: \.self) { count in
                            Text("前 \(count) 个").tag(count)
                        }
                    }.labelsHidden().controlSize(.small).fixedSize()
                    Spacer()
                    switch state.diskScan {
                    case .idle:
                        Button("扫描大文件", action: state.actions.scanDisk)
                    case .scanning:
                        ProgressView().controlSize(.small)
                        Text("正在扫描…").foregroundStyle(Theme.sub)
                    case .finished(let date):
                        Text(DurationFormat.clock(date)).foregroundStyle(Theme.sub).monospacedDigit()
                        Button("重新扫描", action: state.actions.scanDisk)
                    }
                }
                if state.diskFiles.isEmpty {
                    if case .finished = state.diskScan {
                        Text("未找到可读取的文件。").foregroundStyle(Theme.sub)
                    } else {
                        Text("仅扫描有权访问的非隐藏文件。扫描大容量卷可能需要几分钟。").foregroundStyle(Theme.sub)
                    }
                } else {
                    Divider()
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(state.diskFiles.prefix(options.limit)) { file in
                                fileRow(file)
                            }
                        }
                    }.id(options.limit)
                }
            }.font(.system(size: 12))
        }
    }

    private func fileRow(_ file: DiskFileEntry) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "doc").foregroundStyle(Theme.sub)
            Text(file.name).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
            Text(file.directory).foregroundStyle(Theme.sub).truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(bytes(file.bytes)).monospacedDigit().fontWeight(.medium)
                .frame(width: 74, alignment: .trailing)
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: file.path)])
            } label: {
                Label("在访达中显示", systemImage: "magnifyingglass").labelStyle(.iconOnly)
            }.buttonStyle(.plain).help("在访达中显示")
        }.lineLimit(1).help(file.path).padding(.trailing, 12).frame(height: 29)
    }
}
