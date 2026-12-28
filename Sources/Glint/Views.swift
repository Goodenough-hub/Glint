import SwiftUI
import GlintCore

// MARK: - Basic components

struct SymbolIcon: View {
    let name: String
    var size: CGFloat = 15
    var weight: Font.Weight = .semibold

    var body: some View {
        Image(systemName: name)
            .font(.system(size: size, weight: weight))
            .symbolRenderingMode(.monochrome)
            .frame(width: size + 2, height: size + 2)
    }
}

final class HoverModel: ObservableObject {
    @Published var value = false
}

@propertyWrapper
struct HoverFlag: DynamicProperty {
    @ObservedObject private var model = HoverModel()

    var wrappedValue: Bool {
        get { model.value }
        nonmutating set { model.value = newValue }
    }
}

struct HoverButton<Label: View>: View {
    let action: () -> Void
    var baseBackground: Color = .clear
    var hoverBackground: Color? = Theme.soft
    var cornerRadius: CGFloat = 7
    @ViewBuilder let label: () -> Label
    @HoverFlag private var hovering

    var body: some View {
        Button(action: action) {
            label()
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(hovering ? (hoverBackground ?? baseBackground) : baseBackground)
        )
        .onHover { hovering = $0 }
    }
}

struct BadgeText: View {
    let text: String
    var color: Color = Theme.key
    var background: Color = Theme.tint

    var body: some View {
        Text(text)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(background))
            .lineLimit(1)
    }
}

struct PlainCard<Content: View>: View {
    var padding: CGFloat = 9
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(Theme.card)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(Theme.line.opacity(0.55), lineWidth: 0.7)
            )
    }
}

struct SectionHeader: View {
    let title: String
    var right: String = ""

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(title)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(Theme.sub)
                .textCase(.uppercase)
                .tracking(0.4)
            Spacer(minLength: 4)
            if !right.isEmpty {
                Text(right)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.sub)
                    .lineLimit(1)
            }
        }
        .padding(.bottom, 6)
    }
}

struct LegendItem: View {
    let color: Color
    let text: String

    var body: some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(color)
                .frame(width: 7, height: 7)
            Text(text)
                .font(.system(size: 11))
                .foregroundStyle(Theme.sub)
        }
    }
}

struct KeyValueGrid: View {
    struct Item: Identifiable {
        let id = UUID()
        let label: String
        let value: String
        var color: Color = Theme.front
        var dot: Color? = nil
    }

    let items: [Item]

    private let columns = [
        GridItem(.flexible(minimum: 50), spacing: 5),
        GridItem(.flexible(minimum: 50), spacing: 5),
        GridItem(.flexible(minimum: 50), spacing: 5),
    ]

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 5) {
            ForEach(items) { item in
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 3) {
                        if let dot = item.dot {
                            RoundedRectangle(cornerRadius: 1.5)
                                .fill(dot)
                                .frame(width: 6, height: 6)
                        }
                        Text(item.label)
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.sub)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    Text(item.value)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(item.color)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 7)
                .padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.field))
            }
        }
    }
}

struct StackBar: View {
    struct Segment {
        let fraction: Double
        let color: Color
        var opacity: Double = 1
    }

    let segments: [Segment]
    var height: CGFloat = 8

    var body: some View {
        GeometryReader { geo in
            let usable = max(0, geo.size.width - CGFloat(max(0, segments.count - 1)))
            HStack(spacing: 1) {
                ForEach(Array(segments.enumerated()), id: \.offset) { _, segment in
                    let fraction = max(0, min(1, segment.fraction))
                    Rectangle()
                        .fill(segment.color.opacity(segment.opacity))
                        .frame(width: max(0, usable * fraction))
                }
                Spacer(minLength: 0)
            }
        }
        .frame(height: height)
        .background(RoundedRectangle(cornerRadius: height / 2, style: .continuous).fill(Theme.soft))
        .clipShape(RoundedRectangle(cornerRadius: height / 2, style: .continuous))
    }
}

struct TrendChart: View {
    let primary: [Double]
    let secondary: [Double]?
    let colorA: Color
    let colorB: Color?
    var upperBound: Double? = nil
    var height: CGFloat = 50

    var body: some View {
        Canvas { context, size in
            let pad: CGFloat = 2
            let rect = CGRect(
                x: pad,
                y: pad,
                width: max(0, size.width - pad * 2),
                height: max(0, size.height - pad * 2)
            )
            guard rect.width > 0, rect.height > 0 else { return }

            var grid = Path()
            for step in 1...3 {
                let y = rect.minY + rect.height * CGFloat(step) / 4
                grid.move(to: CGPoint(x: rect.minX, y: y))
                grid.addLine(to: CGPoint(x: rect.maxX, y: y))
            }
            context.stroke(
                grid,
                with: .color(Theme.front.opacity(0.08)),
                style: StrokeStyle(lineWidth: 1, dash: [2, 3])
            )

            let allValues = primary + (secondary ?? [])
            let finite = allValues.filter { $0.isFinite }
            let autoMax = max(1, finite.max() ?? 0)
            let top = max(0.0001, upperBound ?? autoMax * 1.12)

            draw(series: primary, color: colorA, fillOpacity: 0.18, in: rect, top: top, context: &context)
            if let secondary, let colorB {
                draw(series: secondary, color: colorB, fillOpacity: 0.22, in: rect, top: top, context: &context)
            }
        }
        .frame(height: height)
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.chartBackground))
    }

    private func draw(
        series: [Double],
        color: Color,
        fillOpacity: Double,
        in rect: CGRect,
        top: Double,
        context: inout GraphicsContext
    ) {
        let count = series.count
        guard count > 1 else { return }
        let stepX = rect.width / CGFloat(max(1, count - 1))

        var line = Path()
        var area = Path()
        var open = false
        var segmentStartX: CGFloat?
        var lastX: CGFloat = rect.minX

        func flushArea() {
            guard let startX = segmentStartX, open else { return }
            area.addLine(to: CGPoint(x: lastX, y: rect.maxY))
            area.addLine(to: CGPoint(x: startX, y: rect.maxY))
            area.closeSubpath()
            segmentStartX = nil
        }

        for (index, raw) in series.enumerated() {
            guard raw.isFinite else {
                if open { flushArea() }
                open = false
                continue
            }
            let x = rect.minX + CGFloat(index) * stepX
            let ratio = max(0, min(1, raw / top))
            let y = rect.maxY - rect.height * CGFloat(ratio)
            let point = CGPoint(x: x, y: y)
            if open {
                line.addLine(to: point)
                area.addLine(to: point)
            } else {
                line.move(to: point)
                area.move(to: point)
                segmentStartX = x
                open = true
            }
            lastX = x
        }
        if open { flushArea() }

        context.fill(area, with: .color(color.opacity(fillOpacity)))
        context.stroke(
            line,
            with: .color(color),
            style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round)
        )
    }
}

struct ProcessRow: View {
    let name: String
    let value: String
    let fraction: Double
    let color: Color

    var body: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
            Text(name)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Theme.front)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 4)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Theme.soft)
                    .frame(width: 46, height: 4)
                Capsule()
                    .fill(color)
                    .frame(width: max(2, 46 * max(0, min(1, fraction))), height: 4)
            }
            Text(value)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(Theme.front)
                .monospacedDigit()
                .lineLimit(1)
                .frame(minWidth: 48, alignment: .trailing)
        }
        .padding(.horizontal, 2)
        .padding(.vertical, 3)
    }
}

struct ProcessList: View {
    let rows: [ProcessRowModel]
    var emptyText = "等待进程采样…"

    var body: some View {
        VStack(spacing: 4) {
            if rows.isEmpty {
                Text(emptyText)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.sub)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 6)
            } else {
                ForEach(rows) { row in
                    ProcessRow(name: row.name, value: row.value, fraction: row.fraction, color: row.color)
                }
            }
        }
    }
}

struct ProcessRowModel: Identifiable {
    let id = UUID()
    let name: String
    let value: String
    let fraction: Double
    let color: Color
}

/// 所选卷上最大的几个文件；名称 + 大小 + 相对最大值的比例条。
struct DiskFileList: View {
    let files: [DiskFileEntry]
    var limit = DiskFileScanner.defaultLimit
    var emptyText = "正在扫描所选卷…"

    var body: some View {
        let shown = Array(files.prefix(limit))
        let maxBytes = shown.first?.bytes ?? 0
        VStack(spacing: 4) {
            if shown.isEmpty {
                Text(emptyText)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.sub)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 6)
            } else {
                ForEach(shown) { file in
                    HStack(spacing: 7) {
                        Text(file.name)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(Theme.front)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help(file.directory)
                        Spacer(minLength: 4)
                        ZStack(alignment: .leading) {
                            Capsule().fill(Theme.soft).frame(width: 46, height: 4)
                            Capsule()
                                .fill(Theme.key)
                                .frame(width: maxBytes > 0 ? max(2, 46 * CGFloat(file.bytes) / CGFloat(maxBytes)) : 0, height: 4)
                        }
                        Text(ByteFormat.compact(Double(file.bytes)))
                            .font(.system(size: 11, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(Theme.sub)
                            .frame(width: 52, alignment: .trailing)
                    }
                }
            }
        }
    }
}

// MARK: - Panel page content

struct PanelView: View {
    @ObservedObject var state: AppState
    let entryID: String
    let onBack: () -> Void

    private var page: PanelPage { state.page }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, 2)
                .padding(.top, 1)
                .padding(.bottom, 8)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(Theme.line).frame(height: 1)
                }
                .padding(.bottom, 8)

            content
                .environment(\.colorScheme, colorScheme)

            footer
                .padding(.top, 6)
                .overlay(alignment: .top) {
                    Rectangle().fill(Theme.line).frame(height: 1)
                }
                .padding(.top, 4)
        }
        .padding(.leading, 12)
        .padding(.trailing, 12)
        .padding(.top, 11)
        .padding(.bottom, 9)
        .frame(width: 352)
        .background(Theme.sheet)
    }

    private var colorScheme: ColorScheme {
        NSApp?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .dark : .light
    }

    private var header: some View {
        HStack(spacing: 7) {
            if page != .home && PanelPage(entryID: entryID) == .home {
                HoverButton(action: onBack) {
                    SymbolIcon(name: "chevron.left", size: 13)
                        .foregroundStyle(Theme.front)
                        .frame(width: 22, height: 22)
                }
            } else {
                SymbolIcon(name: symbol(for: page), size: 14)
                    .foregroundStyle(Theme.front)
            }
            Text(page.title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.front)
                .lineLimit(1)
            BadgeText(text: badge)
            Spacer(minLength: 4)
            HoverButton(action: { state.pinned.toggle() }) {
                SymbolIcon(name: state.pinned ? "pin.fill" : "pin", size: 12)
                    .foregroundStyle(state.pinned ? Theme.key : Theme.sub)
                    .frame(width: 24, height: 24)
            }
            .help(state.pinned ? "取消固定（点击外部不再自动关闭）" : "固定弹窗（点击外部不关闭）")
            HoverButton(action: { state.actions.closePanel() }) {
                SymbolIcon(name: "xmark", size: 12)
                    .foregroundStyle(Theme.sub)
                    .frame(width: 24, height: 24)
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch page {
        case .home: HomePage(state: state, preferences: state.preferences)
        case .shot: ShotPage(state: state)
        case .cpu: CPUPage(state: state)
        case .mem: MemoryPage(state: state)
        case .ssd: DiskPage(state: state)
        case .net: NetworkPage(state: state)
        }
    }

    private var footer: some View {
        HStack(spacing: 6) {
            Text(state.footerStatus)
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.sub)
                .lineLimit(1)
            Spacer(minLength: 4)
            HoverButton(action: { state.actions.openSettings() }) {
                HStack(spacing: 4) {
                    SymbolIcon(name: "slider.horizontal.3", size: 11)
                    Text("偏好设置")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .foregroundStyle(Theme.key)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
            }
            HoverButton(action: { state.actions.quit() }, hoverBackground: Theme.sys.opacity(0.12)) {
                HStack(spacing: 4) {
                    SymbolIcon(name: "power", size: 11)
                    Text("退出")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .foregroundStyle(Theme.sys)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
            }
            .help("退出 Glint")
        }
    }

    private var badge: String {
        let snap = state.snapshot
        switch page {
        case .home:
            return "\(state.shortCPUName) · \(snap.memory.pressureTitle)"
        case .shot:
            return "SCScreenshot"
        case .cpu:
            return "\(max(snap.coreCount, snap.perCore.count)) 核"
        case .mem:
            return "压力 \(snap.memory.pressureTitle)"
        case .ssd:
            return snap.disk.total > 0 ? "已用 \(ByteFormat.percent(snap.disk.usedRatio * 100))" : "监控卷不可用"
        case .net:
            return snap.network.interface.isEmpty ? "无活动接口" : snap.network.interface
        }
    }

    private func symbol(for page: PanelPage) -> String {
        switch page {
        case .home: return "waveform.path.ecg"
        case .shot: return "camera.viewfinder"
        case .cpu: return "cpu"
        case .mem: return "memorychip"
        case .ssd: return "internaldrive"
        case .net: return "network"
        }
    }
}

struct HomePage: View {
    @ObservedObject var state: AppState
    @ObservedObject var preferences: Preferences

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            tools
            HStack(spacing: 6) {
                Text(state.displayNote)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HoverButton(action: { state.page = .shot }) {
                    Text("全部截图 ›").fixedSize()
                }
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Theme.key)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.tint))

            overviewCards
            bottomCard
        }
    }

    @ViewBuilder
    private var bottomCard: some View {
        PlainCard(padding: 9) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(bottomCardTitle)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Theme.sub)
                        .textCase(.uppercase)
                        .tracking(0.4)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Menu {
                        ForEach(MonitorPreferences.HomeCard.allCases) { card in
                            Button {
                                preferences.monitor.homeCard = card
                            } label: {
                                if preferences.monitor.homeCard == card {
                                    Label(card.title, systemImage: "checkmark")
                                } else {
                                    Text(card.title)
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Text(preferences.monitor.homeCard.title)
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 8.5, weight: .semibold))
                        }
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Theme.key)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Theme.tint))
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("切换概览底部卡片")
                }
                .padding(.bottom, 6)

                bottomCardContent
            }
        }
    }

    private var bottomCardTitle: String {
        switch preferences.monitor.homeCard {
        case .cpu: return "CPU Top 5"
        case .memory: return "物理内存 Top 5"
        case .disk:
            let disk = state.snapshot.disk
            return disk.total > 0 ? "SSD · \(disk.name)" : "SSD · 监控卷不可用"
        case .network:
            return "网络带宽 Top 5"
        }
    }

    @ViewBuilder
    private var bottomCardContent: some View {
        switch preferences.monitor.homeCard {
        case .cpu:
            ProcessList(rows: cpuTopRows)
        case .memory:
            ProcessList(rows: footprintRows(samples: state.processes, limit: 5))
        case .disk:
            let disk = state.snapshot.disk
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    LegendItem(color: Theme.key, text: disk.total > 0 ? "已用 \(ByteFormat.compact(Double(disk.used)))" : "已用 --")
                    LegendItem(color: Theme.soft, text: disk.total > 0 ? "可用 \(ByteFormat.compact(Double(disk.available)))" : "可用 --")
                    Spacer()
                    Text(disk.total > 0 ? ByteFormat.percent(disk.usedRatio * 100) : "--")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.sub)
                }
                DiskFileList(files: state.diskFiles, emptyText: disk.total > 0 ? "正在扫描所选卷…" : "监控卷不可用")
            }
        case .network:
            let unit = preferences.monitor.network
            ProcessList(
                rows: networkRows(samples: state.processes, unit: unit, limit: 5),
                emptyText: state.processes.isEmpty ? "等待网络采样…" : "当前无活跃带宽占用"
            )
        }
    }

    private var cpuTopRows: [ProcessRowModel] {
        let palette: [Color] = [Theme.usr, Theme.sys, Theme.purple, Theme.key, Theme.sub]
        return ProcessSample.topByCPU(state.processes, limit: 5)
            .enumerated()
            .map { index, sample in
                ProcessRowModel(
                    name: sample.name,
                    value: "\(ByteFormat.percent(sample.cpuPercent)) · 单核",
                    fraction: min(1, max(0, sample.cpuPercent / 100)),
                    color: palette[index % palette.count]
                )
            }
    }

    private var tools: some View {
        LazyVGrid(
            columns: [GridItem(.flexible(), spacing: 5), GridItem(.flexible(), spacing: 5),
                      GridItem(.flexible(), spacing: 5), GridItem(.flexible(), spacing: 5)],
            spacing: 5
        ) {
            ForEach([CaptureAction.region, .window, .screen, .pinClipboard]) { item in
                ToolButton(icon: item.icon, title: item.shortTitle, shortcut: state.shortcuts[item] ?? "") {
                    state.actions.capture(item)
                }
            }
        }
    }

    private var overviewCards: some View {
        let disk = state.snapshot.disk
        let unit = preferences.monitor.network
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 5), GridItem(.flexible(), spacing: 5)], spacing: 5) {
            OverviewCard(
                icon: "cpu",
                title: "CPU",
                right: state.hasSample ? ByteFormat.percent(state.snapshot.cpu.active) : "--",
                rightColor: Theme.usr,
                value: state.hasSample ? "\(ByteFormat.percent(state.snapshot.cpu.active)) 负载" : "--",
                segments: cpuSegments,
                leftSub: "用户 \(ByteFormat.percent(state.snapshot.cpu.user))",
                rightSub: "系统 \(ByteFormat.percent(state.snapshot.cpu.system)) ›"
            ) { state.page = .cpu }

            OverviewCard(
                icon: "memorychip",
                title: "内存",
                right: state.snapshot.memory.pressureTitle,
                rightColor: pressureColor,
                value: memoryValue,
                segments: memorySegments,
                leftSub: "压缩 \(ByteFormat.compact(Double(state.snapshot.memory.compressed)))",
                rightSub: "交换 \(ByteFormat.compact(Double(state.snapshot.memory.swapUsed))) ›"
            ) { state.page = .mem }

            OverviewCard(
                icon: "internaldrive",
                title: "SSD",
                right: disk.total > 0 ? ByteFormat.percent(disk.usedRatio * 100) : "--",
                rightColor: Theme.front,
                value: disk.total > 0 ? "\(ByteFormat.string(Double(disk.available))) 可用" : "监控卷不可用",
                segments: [StackBar.Segment(fraction: disk.usedRatio, color: Theme.key)],
                leftSub: disk.name,
                rightSub: disk.total > 0 ? "\(ByteFormat.compact(Double(disk.total))) ›" : "-- ›"
            ) { state.page = .ssd }

            OverviewCard(
                icon: "network",
                title: "网络",
                right: state.snapshot.network.interface.isEmpty ? "离线" : state.snapshot.network.interface,
                rightColor: state.snapshot.network.interface.isEmpty ? Theme.sub : Theme.ok,
                value: "↓ \(unit.rate(state.snapshot.network.downPerSecond))",
                segments: networkSegments,
                leftSub: "↑ \(unit.rate(state.snapshot.network.upPerSecond))",
                rightSub: state.snapshot.network.ipv4.isEmpty ? "无 IP" : "\(state.snapshot.network.ipv4) ›"
            ) { state.page = .net }
        }
    }

    private var cpuSegments: [StackBar.Segment] {
        guard state.hasSample else { return [] }
        return [
            StackBar.Segment(fraction: state.snapshot.cpu.user / 100, color: Theme.usr),
            StackBar.Segment(fraction: state.snapshot.cpu.system / 100, color: Theme.sys),
        ]
    }

    private var memorySegments: [StackBar.Segment] {
        let mem = state.snapshot.memory
        guard mem.total > 0 else { return [] }
        let total = Double(mem.total)
        return [
            StackBar.Segment(fraction: Double(mem.app) / total, color: Theme.usr),
            StackBar.Segment(fraction: Double(mem.wired) / total, color: Theme.warn),
            StackBar.Segment(fraction: Double(mem.compressed) / total, color: Theme.purple),
        ]
    }

    private var networkSegments: [StackBar.Segment] {
        let net = state.snapshot.network
        let sum = net.downPerSecond + net.upPerSecond
        guard sum > 0 else { return [] }
        return [
            StackBar.Segment(fraction: net.downPerSecond / sum, color: Theme.usr),
            StackBar.Segment(fraction: net.upPerSecond / sum, color: Theme.sys),
        ]
    }

    private var memoryValue: String {
        let mem = state.snapshot.memory
        guard mem.total > 0 else { return "--" }
        return "\(ByteFormat.compact(Double(mem.used))) / \(ByteFormat.compact(Double(mem.total)))"
    }

    private var pressureColor: Color {
        let mem = state.snapshot.memory
        if mem.isCritical { return Theme.sys }
        if mem.isWarning { return Theme.warn }
        return Theme.ok
    }
}

struct ToolButton: View {
    let icon: String
    let title: String
    let shortcut: String
    let action: () -> Void
    @HoverFlag private var hovering

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .semibold))
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                Text(shortcut)
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .foregroundStyle(hovering ? Theme.key : Theme.sub)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .foregroundStyle(hovering ? Theme.key : Theme.front)
            .frame(maxWidth: .infinity)
            .padding(.top, 7)
            .padding(.bottom, 6)
            .padding(.horizontal, 2)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(hovering ? Theme.tint : Theme.card)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(hovering ? Theme.key : Theme.line.opacity(0.55), lineWidth: 0.7)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

struct OverviewCard: View {
    let icon: String
    let title: String
    let right: String
    let rightColor: Color
    let value: String
    let segments: [StackBar.Segment]
    let leftSub: String
    let rightSub: String
    let action: () -> Void
    @HoverFlag private var hovering

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Image(systemName: icon)
                        .font(.system(size: 12, weight: .semibold))
                    Text(title)
                        .font(.system(size: 11.5, weight: .semibold))
                    Spacer(minLength: 2)
                    Text(right)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(rightColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .foregroundStyle(hovering ? Theme.key : Theme.front)
                Text(value)
                    .font(.system(size: 14.5, weight: .bold))
                    .foregroundStyle(hovering ? Theme.key : Theme.front)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .monospacedDigit()
                StackBar(segments: segments, height: 6)
                HStack(spacing: 4) {
                    Text(leftSub)
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                    Spacer(minLength: 2)
                    Text(rightSub)
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                }
                .font(.system(size: 10))
                .foregroundStyle(Theme.sub)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(hovering ? Theme.tint : Theme.card)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(hovering ? Theme.key.opacity(0.6) : Theme.line.opacity(0.55), lineWidth: 0.7)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private extension CaptureAction {
    var icon: String {
        switch self {
        case .region: return "camera.viewfinder"
        case .window: return "macwindow"
        case .screen: return "display"
        case .scroll: return "arrow.up.and.down.square"
        case .video: return "video"
        case .gif: return "film"
        case .ocr: return "text.viewfinder"
        case .delay: return "timer"
        case .repeatRegion: return "rectangle.dashed"
        case .pinClipboard: return "pin"
        }
    }

    var shortTitle: String {
        switch self {
        case .region: return "区域"
        case .window: return "窗口"
        case .screen: return "当前屏"
        case .pinClipboard: return "贴图"
        default: return title
        }
    }

    var hint: String {
        switch self {
        case .region: return "拖动框选要截取的区域"
        case .window: return "点选窗口，空格切换区域"
        case .screen: return "截取指针所在的整屏"
        case .scroll: return "框选后向上或向下滚动，拼成长图"
        case .video: return "框选录制范围，保存无声 MP4"
        case .gif: return "框选录制范围，保存动图"
        case .ocr: return "框选后在本机识别并复制文字"
        case .delay: return "倒计时后截取当前屏幕"
        case .repeatRegion: return "重新截取上次区域"
        case .pinClipboard: return "置顶悬浮 · 滚轮缩放"
        }
    }
}

struct ShotPage: View {
    @ObservedObject var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            PlainCard(padding: 9) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        SectionHeader(title: "快捷捕获", right: "")
                        HoverButton(action: state.actions.openHotKeys) {
                            Text("快捷键…").font(.system(size: 11)).foregroundStyle(Theme.key).fixedSize()
                        }
                    }
                    ScrollView {
                        VStack(spacing: 1) {
                            ForEach(CaptureAction.allCases) { item in
                                ShotActionRow(icon: item.icon, title: item.title, subtitle: item.hint,
                                              key: state.shortcuts[item] ?? "") {
                                    state.actions.capture(item)
                                }
                            }
                        }
                    }
                    .frame(height: 300)
                }
            }

            PlainCard(padding: 9) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("活跃贴图 (\(state.pins.count) / \(CapturePreferences.maxPins))")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(Theme.sub)
                            .textCase(.uppercase)
                        Spacer()
                        if !state.pins.isEmpty {
                            Button("全部关闭") { state.actions.closeAllPins() }
                                .buttonStyle(.plain)
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(Theme.key)
                        }
                        Text("占用 \(pinBudgetText)")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.sub)
                            .monospacedDigit()
                    }
                    .padding(.bottom, 2)

                    if state.pins.isEmpty {
                        Text("暂无贴图 · 截图或从剪贴板贴图后显示")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.sub)
                            .padding(.vertical, 4)
                    } else {
                        ForEach(state.pins) { pin in
                            HStack(spacing: 6) {
                                Image(systemName: "pin.fill")
                                    .font(.system(size: 10))
                                    .foregroundStyle(Theme.purple)
                                Text(pin.title)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(Theme.front)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer(minLength: 4)
                                Text("\(pin.width)×\(pin.height) · \(mib(pin.bytes))")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(Theme.sub)
                                    .monospacedDigit()
                                Button {
                                    state.actions.closePin(pin.id)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 12))
                                        .foregroundStyle(Theme.sub)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.vertical, 4)
                            .overlay(alignment: .top) {
                                Rectangle().fill(Theme.line).frame(height: 1)
                            }
                        }
                    }
                }
            }

            Text(state.hotkeyError.map { "快捷键注册失败：\($0)" } ?? state.displayNote)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(state.hotkeyError == nil ? Theme.key : Theme.sys)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(state.hotkeyError == nil ? Theme.tint : Theme.sys.opacity(0.12))
                )
        }
    }

    private var pinBudgetText: String {
        let total = state.pins.reduce(0) { $0 + $1.bytes }
        let budgetMiB = PinManager.budgetBytes / 1_048_576
        return "\(mib(total)) / \(budgetMiB) MiB"
    }

    private func mib(_ bytes: Int) -> String {
        String(format: "%.1f MiB", Double(bytes) / 1_048_576.0)
    }
}

struct ShotActionRow: View {
    let icon: String
    let title: String
    let subtitle: String
    let key: String
    let action: () -> Void
    @HoverFlag private var hovering

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(hovering ? Theme.key : Theme.front)
                    .frame(width: 20)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(hovering ? Theme.key : Theme.front)
                    Text(subtitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.sub)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Text(key)
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(Theme.sub)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Theme.soft))
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hovering ? Theme.tint : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

struct CPUPage: View {
    @ObservedObject var state: AppState

    var body: some View {
        let snap = state.snapshot
        VStack(alignment: .leading, spacing: 7) {
            PlainCard(padding: 9) {
                VStack(alignment: .leading, spacing: 0) {
                    SectionHeader(
                        title: "处理器负载 · \(snap.cpuName.isEmpty ? "本机 CPU" : snap.cpuName)",
                        right: "\(max(snap.coreCount, snap.perCore.count)) 核"
                    )
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(state.hasSample ? ByteFormat.percent(snap.cpu.active) : "--")")
                            .font(.system(size: 24, weight: .bold))
                            .foregroundStyle(Theme.front)
                            .monospacedDigit()
                        + Text(" 整机负载")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Theme.sub)
                        Spacer(minLength: 4)
                        HStack(spacing: 8) {
                            LegendItem(color: Theme.usr, text: "用户 \(ByteFormat.percent(snap.cpu.user))")
                            LegendItem(color: Theme.sys, text: "系统 \(ByteFormat.percent(snap.cpu.system))")
                            Text("空闲 \(ByteFormat.percent(snap.cpu.idle))")
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.sub)
                        }
                    }
                    .padding(.bottom, 4)

                    TrendChart(
                        primary: Array(state.history.cpuUser.suffix(60)),
                        secondary: Array(state.history.cpuSystem.suffix(60)),
                        colorA: Theme.usr,
                        colorB: Theme.sys,
                        upperBound: 100
                    )
                    .padding(.bottom, 6)

                    if snap.perCore.isEmpty {
                        Text("等待每核采样…")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.sub)
                            .padding(.vertical, 8)
                    } else {
                        LazyVGrid(
                            columns: Array(repeating: GridItem(.flexible(minimum: 18), spacing: 4), count: 8),
                            spacing: 4
                        ) {
                            ForEach(Array(snap.perCore.enumerated()), id: \.offset) { index, load in
                                CoreCell(index: index, load: load)
                            }
                        }
                        .padding(.top, 2)
                    }

                    KeyValueGrid(items: [
                        .init(label: "平均负载 Load", value: String(format: "%.2f · %.2f · %.2f", snap.loadAverage.0, snap.loadAverage.1, snap.loadAverage.2)),
                        .init(label: "CPU 型号", value: snap.cpuName.isEmpty ? "--" : snap.cpuName),
                        .init(label: "运行时间 Uptime", value: snap.uptime > 0 ? DurationFormat.uptime(snap.uptime) : "--"),
                    ])
                    .padding(.top, 6)
                }
            }

            PlainCard(padding: 9) {
                VStack(alignment: .leading, spacing: 0) {
                    SectionHeader(title: "进程排行 (按单核 100%)", right: "PID / 占用")
                    ProcessList(rows: cpuRows)
                }
            }
        }
    }

    private var cpuRows: [ProcessRowModel] {
        let palette: [Color] = [Theme.usr, Theme.sys, Theme.purple, Theme.key, Theme.sub]
        return state.processes
            .sorted { $0.cpuPercent > $1.cpuPercent }
            .prefix(5)
            .enumerated()
            .map { index, sample in
                ProcessRowModel(
                    name: sample.name,
                    value: "\(ByteFormat.percent(sample.cpuPercent)) · 单核",
                    fraction: min(1, max(0, sample.cpuPercent / 100)),
                    color: palette[index % palette.count]
                )
            }
    }
}

struct CoreCell: View {
    let index: Int
    let load: CPULoad

    var body: some View {
        VStack(spacing: 2) {
            GeometryReader { geo in
                let h = geo.size.height
                ZStack(alignment: .bottom) {
                    Theme.soft
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        Rectangle()
                            .fill(Theme.usr.opacity(0.9))
                            .frame(height: h * CGFloat(max(0, min(1, load.user / 100))))
                        Rectangle()
                            .fill(Theme.sys.opacity(0.9))
                            .frame(height: h * CGFloat(max(0, min(1, load.system / 100))))
                    }
                }
            }
            .frame(height: 22)
            .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
            Text("\(index + 1)")
                .font(.system(size: 9))
                .foregroundStyle(Theme.sub)
                .monospacedDigit()
        }
        .padding(.horizontal, 2)
        .padding(.vertical, 3)
        .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Theme.field))
    }
}

struct MemoryPage: View {
    @ObservedObject var state: AppState

    var body: some View {
        let snap = state.snapshot
        let mem = snap.memory
        VStack(alignment: .leading, spacing: 7) {
            PlainCard(padding: 9) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text("内存压力状态")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(Theme.sub)
                            .textCase(.uppercase)
                            .tracking(0.4)
                        Spacer()
                        Text("● \(mem.pressureTitle)")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(pressureColor)
                    }
                    .padding(.bottom, 6)

                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(mem.total > 0 ? ByteFormat.string(Double(mem.used)) : "--")
                            .font(.system(size: 24, weight: .bold))
                            .foregroundStyle(Theme.front)
                            .monospacedDigit()
                        + Text(mem.total > 0 ? " 已用 / \(ByteFormat.string(Double(mem.total))) (\(ByteFormat.percent(mem.usedRatio * 100)))" : " 等待采样")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Theme.sub)
                        Spacer(minLength: 4)
                        Text(mem.total > 0 ? "可用 \(ByteFormat.compact(Double(mem.available)))" : "--")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.sub)
                    }
                    .padding(.bottom, 4)

                    TrendChart(
                        primary: Array(state.history.memUsed.suffix(60)),
                        secondary: nil,
                        colorA: pressureColor == Theme.ok ? Theme.ok : pressureColor,
                        colorB: nil,
                        upperBound: 100
                    )
                    .padding(.bottom, 6)

                    StackBar(segments: memorySegments, height: 8)
                        .padding(.bottom, 4)

                    HStack(spacing: 8) {
                        LegendItem(color: Theme.usr, text: "App \(ByteFormat.compact(Double(mem.app)))")
                        LegendItem(color: Theme.warn, text: "联动 \(ByteFormat.compact(Double(mem.wired)))")
                        LegendItem(color: Theme.purple, text: "压缩 \(ByteFormat.compact(Double(mem.compressed)))")
                        LegendItem(color: Theme.key.opacity(0.55), text: "缓存 \(ByteFormat.compact(Double(mem.cached)))")
                    }
                    .padding(.bottom, 6)

                    KeyValueGrid(items: [
                        .init(label: "App 内存", value: mem.total > 0 ? ByteFormat.string(Double(mem.app)) : "--", dot: Theme.usr),
                        .init(label: "联动内存 Wired", value: mem.total > 0 ? ByteFormat.string(Double(mem.wired)) : "--", dot: Theme.warn),
                        .init(label: "压缩内存", value: mem.total > 0 ? ByteFormat.string(Double(mem.compressed)) : "--", dot: Theme.purple),
                        .init(label: "缓存文件 Cached", value: mem.total > 0 ? ByteFormat.string(Double(mem.cached)) : "--", dot: Theme.key.opacity(0.55)),
                        .init(label: "交换空间 Swap", value: "\(ByteFormat.compact(Double(mem.swapUsed))) / \(ByteFormat.compact(Double(mem.swapTotal)))"),
                        .init(label: "可用内存", value: mem.total > 0 ? ByteFormat.string(Double(mem.available)) : "--", color: Theme.ok),
                    ])
                    .padding(.top, 2)
                }
            }

            FootprintCard(samples: state.processes, title: "物理内存足迹 Top 5 (phys_footprint)", limit: 5)
        }
    }

    private var pressureColor: Color {
        let mem = state.snapshot.memory
        if mem.isCritical { return Theme.sys }
        if mem.isWarning { return Theme.warn }
        return Theme.ok
    }

    private var memorySegments: [StackBar.Segment] {
        let mem = state.snapshot.memory
        guard mem.total > 0 else { return [] }
        let total = Double(mem.total)
        return [
            StackBar.Segment(fraction: Double(mem.app) / total, color: Theme.usr),
            StackBar.Segment(fraction: Double(mem.wired) / total, color: Theme.warn),
            StackBar.Segment(fraction: Double(mem.compressed) / total, color: Theme.purple),
            StackBar.Segment(fraction: Double(mem.cached) / total, color: Theme.key, opacity: 0.45),
        ]
    }
}

private func networkRows(samples: [ProcessSample], unit: MonitorPreferences.Network, limit: Int) -> [ProcessRowModel] {
    let sorted = ProcessSample.topByNetwork(samples, limit: limit)
    let maxValue = max(1.0, sorted.first?.netTotalPerSecond ?? 1.0)
    let palette: [Color] = [Theme.usr, Theme.sys, Theme.purple, Theme.key, Theme.sub]
    return sorted.enumerated().map { index, sample in
        ProcessRowModel(
            name: sample.name,
            value: "↓ \(unit.rate(sample.netDownPerSecond, compact: true)) ↑ \(unit.rate(sample.netUpPerSecond, compact: true))",
            fraction: sample.netTotalPerSecond / maxValue,
            color: palette[index % palette.count]
        )
    }
}

private func footprintRows(samples: [ProcessSample], limit: Int) -> [ProcessRowModel] {
    let sorted = ProcessSample.topByFootprint(samples, limit: limit)
    let maxValue = max(1, sorted.first?.footprint ?? 1)
    let palette: [Color] = [Theme.purple, Theme.usr, Theme.warn, Theme.key, Theme.sub]
    return sorted.enumerated().map { index, sample in
        ProcessRowModel(
            name: sample.name,
            value: ByteFormat.string(Double(sample.footprint)),
            fraction: Double(sample.footprint) / Double(maxValue),
            color: palette[index % palette.count]
        )
    }
}

private struct FootprintCard: View {
    let samples: [ProcessSample]
    let title: String
    let limit: Int

    var body: some View {
        PlainCard(padding: 9) {
            VStack(alignment: .leading, spacing: 0) {
                SectionHeader(title: title, right: "占用")
                ProcessList(rows: footprintRows(samples: samples, limit: limit))
            }
        }
    }
}

struct DiskPage: View {
    @ObservedObject var state: AppState

    var body: some View {
        let disk = state.snapshot.disk
        VStack(alignment: .leading, spacing: 7) {
            PlainCard(padding: 9) {
                VStack(alignment: .leading, spacing: 0) {
                    SectionHeader(
                        title: disk.total > 0 ? "监控卷 · \(disk.name)" : "监控卷不可用",
                        right: "实时采样 · 60 秒缓存"
                    )
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(disk.total > 0 ? ByteFormat.string(Double(disk.available)) : "--")
                            .font(.system(size: 24, weight: .bold))
                            .foregroundStyle(Theme.front)
                            .monospacedDigit()
                        + Text(disk.total > 0 ? " 可用 / \(ByteFormat.compact(Double(disk.total)))" : " 请检查磁盘连接或切换监控卷")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Theme.sub)
                        Spacer(minLength: 4)
                        Text(disk.total > 0 ? "已用 \(ByteFormat.string(Double(disk.used)))" : "--")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.sub)
                    }
                    .padding(.bottom, 8)

                    StackBar(
                        segments: [StackBar.Segment(fraction: disk.usedRatio, color: Theme.key)],
                        height: 8
                    )
                    .padding(.bottom, 4)

                    HStack(spacing: 10) {
                        LegendItem(color: Theme.key, text: disk.total > 0 ? "已用 \(ByteFormat.compact(Double(disk.used)))" : "已用 --")
                        LegendItem(color: Theme.soft, text: disk.total > 0 ? "可用 \(ByteFormat.compact(Double(disk.available)))" : "可用 --")
                        Spacer()
                        Text(disk.total > 0 ? "已用比例 \(ByteFormat.percent(disk.usedRatio * 100))" : "已用比例 --")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.sub)
                    }
                    .padding(.bottom, 2)
                }
            }

            PlainCard(padding: 9) {
                VStack(alignment: .leading, spacing: 0) {
                    SectionHeader(title: "卷信息", right: "按卷统计")
                    KeyValueGrid(items: [
                        .init(label: "卷名称", value: disk.name.isEmpty ? "--" : disk.name),
                        .init(label: "总容量", value: disk.total > 0 ? ByteFormat.string(Double(disk.total)) : "--"),
                        .init(label: "可用空间", value: disk.total > 0 ? ByteFormat.string(Double(disk.available)) : "--", color: Theme.key),
                        .init(label: "已用空间", value: disk.total > 0 ? ByteFormat.string(Double(disk.used)) : "--"),
                        .init(label: "已用比例", value: disk.total > 0 ? ByteFormat.percent(disk.usedRatio * 100) : "--"),
                        .init(label: "刷新间隔", value: "60 秒"),
                    ])
                }
            }

            PlainCard(padding: 9) {
                VStack(alignment: .leading, spacing: 0) {
                    SectionHeader(title: "最大文件 Top 5", right: "打开面板时刷新")
                    DiskFileList(
                        files: state.diskFiles,
                        emptyText: disk.total > 0 ? "正在扫描所选卷…" : "监控卷不可用"
                    )
                }
            }

            PlainCard(padding: 9) {
                VStack(alignment: .leading, spacing: 2) {
                    SectionHeader(title: "采样范围")
                    Text("仅采集所选卷的容量与可用空间，并遍历该卷列出最大的 5 个文件（不含隐藏文件）。在「偏好设置 › 系统监控」中可切换监控卷。")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.sub)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

struct NetworkPage: View {
    @ObservedObject var state: AppState

    var body: some View {
        let net = state.snapshot.network
        let unit = state.preferences.monitor.network
        VStack(alignment: .leading, spacing: 7) {
            PlainCard(padding: 9) {
                VStack(alignment: .leading, spacing: 0) {
                    SectionHeader(
                        title: "接口 · \(net.interface.isEmpty ? "无活动接口" : net.interface)",
                        right: net.ipv4.isEmpty ? "无 IPv4 地址" : net.ipv4
                    )
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(state.hasSample ? unit.rate(net.downPerSecond) : "--")
                            .font(.system(size: 24, weight: .bold))
                            .foregroundStyle(Theme.front)
                            .monospacedDigit()
                        + Text(" 当前下载")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Theme.sub)
                        Spacer(minLength: 4)
                        HStack(spacing: 8) {
                            LegendItem(color: Theme.usr, text: "下载 \(unit.rate(net.downPerSecond))")
                            LegendItem(color: Theme.sys, text: "上传 \(unit.rate(net.upPerSecond))")
                        }
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                    .padding(.bottom, 4)

                    TrendChart(
                        primary: Array(state.history.netDown.suffix(60)),
                        secondary: Array(state.history.netUp.suffix(60)),
                        colorA: Theme.usr,
                        colorB: Theme.sys
                    )
                    .padding(.bottom, 6)

                    KeyValueGrid(items: [
                        .init(label: "活动接口", value: net.interface.isEmpty ? "--" : net.interface),
                        .init(label: "局域网 IP", value: net.ipv4.isEmpty ? "--" : net.ipv4),
                        .init(label: "接口累计流量", value: "↓ \(ByteFormat.compact(Double(net.totalDown))) / ↑ \(ByteFormat.compact(Double(net.totalUp)))"),
                    ])
                }
            }

            PlainCard(padding: 9) {
                VStack(alignment: .leading, spacing: 0) {
                    SectionHeader(title: "网络带宽 Top 5", right: "下载 / 上传")
                    ProcessList(
                        rows: networkRows(samples: state.processes, unit: unit, limit: 5),
                        emptyText: state.processes.isEmpty ? "等待网络采样…" : "当前无活跃带宽占用"
                    )
                }
            }

            PlainCard(padding: 9) {
                VStack(alignment: .leading, spacing: 2) {
                    SectionHeader(title: "采样范围")
                    Text("进程带宽通过系统 nettop 统计外部接口（排除回环，经本地代理的流量归入代理进程），仅在面板打开时每 2 秒刷新。Wi‑Fi 信号与连接列表未纳入本版本。")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.sub)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

// MARK: - AppState display helpers

extension AppState {
    var shortCPUName: String {
        let name = snapshot.cpuName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return "本机" }
        let tokens = name.split(separator: " ").map(String.init)
        if let appleIndex = tokens.firstIndex(where: { $0.caseInsensitiveCompare("Apple") == .orderedSame }),
           appleIndex + 1 < tokens.count {
            return tokens[appleIndex + 1]
        }
        return tokens.first ?? "本机"
    }
}
