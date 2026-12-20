import SwiftUI
import BarLensCore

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
        .frame(height: 50)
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

    var body: some View {
        VStack(spacing: 4) {
            if rows.isEmpty {
                Text("等待进程采样…")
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
            if page != .home && entryID == "home" {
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
        case .home: HomePage(state: state)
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
                    Text("菜单栏设置")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .foregroundStyle(Theme.key)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
            }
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
            return "已用 \(ByteFormat.percent(snap.disk.usedRatio * 100))"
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

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            tools
            Text(state.displayNote)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.key)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.tint))

            overviewCards
            topProcesses
        }
    }

    private var tools: some View {
        LazyVGrid(
            columns: [GridItem(.flexible(), spacing: 5), GridItem(.flexible(), spacing: 5),
                      GridItem(.flexible(), spacing: 5), GridItem(.flexible(), spacing: 5)],
            spacing: 5
        ) {
            ToolButton(icon: "camera.viewfinder", title: "区域", shortcut: "⌥⇧S") {
                state.actions.captureRegion()
            }
            ToolButton(icon: "macwindow", title: "窗口", shortcut: "点击选择") {
                state.actions.captureWindow()
            }
            ToolButton(icon: "display", title: "当前屏", shortcut: "⌥⇧F") {
                state.actions.captureScreen()
            }
            ToolButton(icon: "pin", title: "贴图", shortcut: "⌘⇧V") {
                state.actions.pinFromClipboard()
            }
        }
    }

    private var overviewCards: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 5), GridItem(.flexible(), spacing: 5)], spacing: 5) {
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
                right: ByteFormat.percent(state.snapshot.disk.usedRatio * 100),
                rightColor: Theme.front,
                value: "\(ByteFormat.string(Double(state.snapshot.disk.available))) 可用",
                segments: [StackBar.Segment(fraction: state.snapshot.disk.usedRatio, color: Theme.key)],
                leftSub: state.snapshot.disk.name.isEmpty ? "启动卷" : state.snapshot.disk.name,
                rightSub: "\(ByteFormat.compact(Double(state.snapshot.disk.total))) ›"
            ) { state.page = .ssd }

            OverviewCard(
                icon: "network",
                title: "网络",
                right: state.snapshot.network.interface.isEmpty ? "离线" : state.snapshot.network.interface,
                rightColor: state.snapshot.network.interface.isEmpty ? Theme.sub : Theme.ok,
                value: "↓ \(ByteFormat.rate(state.snapshot.network.downPerSecond))",
                segments: networkSegments,
                leftSub: "↑ \(ByteFormat.rate(state.snapshot.network.upPerSecond))",
                rightSub: state.snapshot.network.ipv4.isEmpty ? "无 IP" : "\(state.snapshot.network.ipv4) ›"
            ) { state.page = .net }
        }
    }

    private var topProcesses: some View {
        let rows: [ProcessRowModel] = state.processes
            .sorted { $0.cpuPercent > $1.cpuPercent }
            .prefix(3)
            .enumerated()
            .map { index, sample in
                let colors = [Theme.sys, Theme.usr, Theme.purple]
                return ProcessRowModel(
                    name: sample.name,
                    value: "\(ByteFormat.percent(sample.cpuPercent)) · 单核",
                    fraction: min(1, max(0, sample.cpuPercent / 100)),
                    color: colors[index % colors.count]
                )
            }
        return PlainCard(padding: 9) {
            VStack(alignment: .leading, spacing: 0) {
                SectionHeader(title: "活跃进程 Top 3", right: "按单核占用")
                ProcessList(rows: rows)
            }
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

struct ShotPage: View {
    @ObservedObject var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            PlainCard(padding: 9) {
                VStack(alignment: .leading, spacing: 2) {
                    SectionHeader(title: "快捷捕获", right: "不常驻帧缓存")
                    ShotActionRow(icon: "camera.viewfinder", title: "区域截图", subtitle: "框选后复制 / 贴图 / 保存 png", key: "⌥ ⇧ S") {
                        state.actions.captureRegion()
                    }
                    ShotActionRow(icon: "macwindow", title: "窗口截图", subtitle: "选择屏幕上的窗口单帧捕获", key: "选择") {
                        state.actions.captureWindow()
                    }
                    ShotActionRow(icon: "display", title: "当前屏截图", subtitle: "捕获指针所在屏幕并复制", key: "⌥ ⇧ F") {
                        state.actions.captureScreen()
                    }
                    ShotActionRow(icon: "pin", title: "从剪贴板贴图", subtitle: "置顶悬浮 · 滚轮缩放", key: "⌘ ⇧ V") {
                        state.actions.pinFromClipboard()
                    }
                }
            }

            PlainCard(padding: 9) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("活跃贴图 (\(state.pins.count) / \(PinManager.maxPins))")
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

            PlainCard(padding: 9) {
                VStack(alignment: .leading, spacing: 0) {
                    SectionHeader(title: "物理内存足迹 Top 4 (phys_footprint)", right: "占用")
                    ProcessList(rows: footprintRows)
                }
            }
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

    private var footprintRows: [ProcessRowModel] {
        let sorted = state.processes.sorted { $0.footprint > $1.footprint }.prefix(4)
        let maxValue = max(1, sorted.first?.footprint ?? 1)
        let palette: [Color] = [Theme.purple, Theme.usr, Theme.warn, Theme.key]
        return sorted.enumerated().map { index, sample in
            ProcessRowModel(
                name: sample.name,
                value: ByteFormat.string(Double(sample.footprint)),
                fraction: Double(sample.footprint) / Double(maxValue),
                color: palette[index % palette.count]
            )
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
                        title: "启动卷 · \(disk.name.isEmpty ? "Macintosh HD" : disk.name)",
                        right: "实时采样 · 60 秒缓存"
                    )
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(disk.total > 0 ? ByteFormat.string(Double(disk.available)) : "--")
                            .font(.system(size: 24, weight: .bold))
                            .foregroundStyle(Theme.front)
                            .monospacedDigit()
                        + Text(disk.total > 0 ? " 可用 / \(ByteFormat.compact(Double(disk.total)))" : " 等待采样")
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
                        LegendItem(color: Theme.key, text: "已用 \(ByteFormat.compact(Double(disk.used)))")
                        LegendItem(color: Theme.soft, text: "可用 \(ByteFormat.compact(Double(disk.available)))")
                        Spacer()
                        Text("已用比例 \(ByteFormat.percent(disk.usedRatio * 100))")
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
                        .init(label: "已用比例", value: ByteFormat.percent(disk.usedRatio * 100)),
                        .init(label: "刷新间隔", value: "60 秒"),
                    ])
                }
            }

            PlainCard(padding: 9) {
                VStack(alignment: .leading, spacing: 2) {
                    SectionHeader(title: "采样范围")
                    Text("当前仅采集启动卷容量与可用空间；磁盘读写速率、SMART 与温度未纳入本版本。")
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
        VStack(alignment: .leading, spacing: 7) {
            PlainCard(padding: 9) {
                VStack(alignment: .leading, spacing: 0) {
                    SectionHeader(
                        title: "接口 · \(net.interface.isEmpty ? "无活动接口" : net.interface)",
                        right: net.ipv4.isEmpty ? "无 IPv4 地址" : net.ipv4
                    )
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(state.hasSample ? ByteFormat.rate(net.downPerSecond) : "--")
                            .font(.system(size: 24, weight: .bold))
                            .foregroundStyle(Theme.front)
                            .monospacedDigit()
                        + Text(" 当前下载")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Theme.sub)
                        Spacer(minLength: 4)
                        HStack(spacing: 8) {
                            LegendItem(color: Theme.usr, text: "下载 \(ByteFormat.rate(net.downPerSecond))")
                            LegendItem(color: Theme.sys, text: "上传 \(ByteFormat.rate(net.upPerSecond))")
                        }
                    }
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
                VStack(alignment: .leading, spacing: 2) {
                    SectionHeader(title: "采样范围")
                    Text("上下行速率按两次采样间的接口字节差计算。Wi‑Fi 信号、网关延迟与连接列表未纳入本版本。")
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

// MARK: - Settings sheet

struct SettingsView: View {
    @ObservedObject var state: AppState
    var onOpenOverview: () -> Void
    var onQuit: () -> Void
    var onClose: () -> Void

    private let moduleIcons: [ModuleID: String] = [
        .shot: "camera.viewfinder",
        .cpu: "cpu",
        .mem: "memorychip",
        .ssd: "internaldrive",
        .net: "network",
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            quickPresets
                .padding(.top, 11)
                .padding(.bottom, 8)
            moduleRows
            footer
                .padding(.top, 8)
                .padding(.bottom, 2)
                .overlay(alignment: .top) {
                    Rectangle().fill(Theme.line).frame(height: 1)
                }
                .padding(.top, 6)
        }
        .padding(.horizontal, 18)
        .padding(.top, 16)
        .padding(.bottom, 13)
        .frame(width: 426)
        .background(
            RoundedRectangle(cornerRadius: 19, style: .continuous)
                .fill(Theme.sheet)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 19, style: .continuous)
                .strokeBorder(Theme.line.opacity(0.55), lineWidth: 0.8)
        )
    }

    private var header: some View {
        HStack(spacing: 6) {
            Text("菜单栏设置")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.front)
            BadgeText(text: "\(state.config.entryCount) 个位置")
            Text(state.barWidth > 0 ? "宽 \(state.barWidth)px" : "\(state.config.barModuleCount) 个模块")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Theme.sub)
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .background(Capsule().fill(Theme.soft))
            Spacer(minLength: 4)
            modeButton(title: state.config.compact ? "微排" : "横排", active: state.config.compact) {
                var next = state.config
                next.compact.toggle()
                state.config = next
            }
            modeButton(title: state.config.colorTint ? "微彩" : "单色", active: state.config.colorTint) {
                var next = state.config
                next.colorTint.toggle()
                state.config = next
            }
            HoverButton(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.sub)
                    .frame(width: 24, height: 24)
            }
        }
    }

    private func modeButton(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        HoverButton(
            action: action,
            baseBackground: active ? Theme.tint : .clear,
            hoverBackground: active ? Theme.tint : Theme.soft,
            cornerRadius: 7
        ) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(active ? Theme.key : Theme.sub)
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
        }
    }

    private var quickPresets: some View {
        HStack(spacing: 4) {
            ForEach(Config.presets) { preset in
                HoverButton(
                    action: { state.applyPreset(preset) },
                    baseBackground: Theme.tint,
                    hoverBackground: Theme.key.opacity(0.18),
                    cornerRadius: 7
                ) {
                    Text(preset.title)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.key)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
            }
        }
    }

    private var moduleRows: some View {
        VStack(spacing: 0) {
            ForEach(Array(ModuleID.allCases.enumerated()), id: \.element) { index, module in
                HStack(spacing: 10) {
                    Image(systemName: moduleIcons[module] ?? "circle")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Theme.front)
                        .frame(width: 22)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(module.title)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(Theme.front)
                        Text(liveDescription(for: module))
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.sub)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 6)
                    placementControl(for: module)
                }
                .frame(minHeight: 52)
                .overlay(alignment: .top) {
                    if index > 0 {
                        Rectangle().fill(Theme.line).frame(height: 1)
                    }
                }
            }
        }
    }

    private func placementControl(for module: ModuleID) -> some View {
        HStack(spacing: 1) {
            ForEach(Placement.allCases, id: \.rawValue) { placement in
                let active = state.config[module] == placement
                Button {
                    state.setPlacement(placement, for: module)
                } label: {
                    Text(placement.title)
                        .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                        .foregroundStyle(active ? Theme.key : Theme.front.opacity(0.8))
                        .frame(width: 50, height: 26)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(active ? Theme.face : .clear)
                        )
                        .shadow(color: active ? Color.black.opacity(0.14) : .clear, radius: 1.5, x: 0, y: 1)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2.5)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.soft))
    }

    private func liveDescription(for module: ModuleID) -> String {
        let snap = state.snapshot
        switch module {
        case .shot:
            return "区域与贴图"
        case .cpu:
            return "整机 \(state.hasSample ? ByteFormat.percent(snap.cpu.active) : "--")"
        case .mem:
            return snap.memory.total > 0 ? "已用 \(ByteFormat.string(Double(snap.memory.used)))" : "内存"
        case .ssd:
            return snap.disk.total > 0 ? "可用 \(ByteFormat.string(Double(snap.disk.available)))" : "SSD"
        case .net:
            return "下载 \(ByteFormat.rate(snap.network.downPerSecond))"
        }
    }

    private var footer: some View {
        HStack(spacing: 6) {
            Text(state.config.entryCount == 0 ? "全部隐藏 · 重新打开应用可找回" : "点击顶栏图标打开监控弹窗")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.sub)
                .lineLimit(1)
            Spacer(minLength: 4)
            HoverButton(action: onOpenOverview) {
                Text("打开概览")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Theme.key)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
            }
            HoverButton(action: onQuit) {
                Text("退出")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Theme.key)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
            }
        }
    }
}
