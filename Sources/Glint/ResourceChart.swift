import GlintCore
import SwiftUI

private final class ChartSelection: ObservableObject {
    @Published var duration = 60
    @Published var hover: CGFloat?
}

struct ResourceChart: View {
    let history: History
    let metric: ResourceMetric
    let unit: MonitorPreferences.Network
    let plotHeight: CGFloat
    @StateObject private var selection = ChartSelection()

    private var labels: (title: String, first: String, second: String) {
        switch metric {
        case .cpu: ("CPU 使用率", "用户", "系统")
        case .memory: ("内存使用率", "已用", "")
        case .disk: ("整机磁盘读写", "读取", "写入")
        case .network: ("接口速率", "下载", "上传")
        }
    }

    private var secondColor: Color { metric == .disk ? Theme.warn : Theme.sys }

    private func formatted(_ value: Double) -> String {
        guard value.isFinite else { return "—" }
        switch metric {
        case .cpu, .memory: return ByteFormat.percent(value)
        case .disk: return ByteFormat.rate(value)
        case .network: return unit.rate(value)
        }
    }

    private func axisLabel(_ value: Double) -> String {
        // 固定 MB/s 时小流量可能全显示为 0.0，刻度仍需区分量级。
        metric == .network ? ByteFormat.rate(value) : formatted(value)
    }

    var body: some View {
        let trend = ResourceTrend(history: history, metric: metric, seconds: Double(selection.duration))
        let cursor = selection.hover.flatMap { trend.nearest(to: $0) }
        let point = selection.hover == nil ? trend.points.last : cursor
        return VStack(spacing: 10) {
            HStack(spacing: 14) {
                Text(labels.title).font(.system(size: 14, weight: .semibold))
                Spacer(minLength: 0)
                if let cursor {
                    Text(clock(cursor.time)).font(.system(size: 11)).foregroundStyle(Theme.sub)
                }
                LegendItem(color: metric.accent, text: labels.first + " " + formatted(point?.first ?? .nan))
                if !labels.second.isEmpty {
                    LegendItem(color: secondColor, text: labels.second + " " + formatted(point?.second ?? .nan))
                }
                Picker("显示时长", selection: $selection.duration) {
                    Text("1 分钟").tag(60)
                    Text("3 分钟").tag(180)
                }
                .pickerStyle(.segmented).labelsHidden().controlSize(.small).frame(width: 114)
            }
            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)

            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .trailing) {
                    Text(axisLabel(trend.ceiling))
                    Spacer()
                    Text(axisLabel(trend.ceiling / 2))
                    Spacer()
                    Text("0")
                }
                .frame(height: plotHeight + 12)
                VStack(spacing: 7) {
                    plot(trend, cursor: cursor)
                        .frame(height: plotHeight)
                        .padding(.top, 6)
                    HStack {
                        if !trend.points.isEmpty {
                            Text(clock(trend.start))
                            Spacer()
                            Text(clock((trend.start + trend.end) / 2))
                            Spacer()
                            Text(clock(trend.end))
                        }
                    }.frame(height: 12)
                }
            }
            .foregroundStyle(Theme.sub).font(.system(size: 10.5)).monospacedDigit()
        }
    }

    private func clock(_ time: TimeInterval) -> String {
        DurationFormat.clock(Date(timeIntervalSinceReferenceDate: time))
    }

    private func plot(_ trend: ResourceTrend, cursor: ResourceTrend.Point?) -> some View {
        GeometryReader { geo in
            Canvas { context, size in
                let width = max(0, size.width - 6), height = max(0, size.height - 6)
                context.translateBy(x: 3, y: 3)
                func x(_ point: ResourceTrend.Point) -> CGFloat {
                    width * (point.time - trend.start) / (trend.end - trend.start)
                }
                func y(_ value: Double) -> CGFloat { height * (1 - value / trend.ceiling) }
                var grid = Path()
                for i in 0...4 {
                    let offset = height * CGFloat(i) / 4
                    grid.move(to: CGPoint(x: 0, y: offset))
                    grid.addLine(to: CGPoint(x: width, y: offset))
                }
                context.stroke(grid, with: .color(Theme.line), style: StrokeStyle(lineWidth: 0.8, dash: [3, 3]))
                if let cursor {
                    var guide = Path()
                    guide.move(to: CGPoint(x: x(cursor), y: 0))
                    guide.addLine(to: CGPoint(x: x(cursor), y: height))
                    context.stroke(guide, with: .color(Theme.sub.opacity(0.6)), lineWidth: 1)
                }
                func series(_ color: Color, value: (ResourceTrend.Point) -> Double?) {
                    var line = Path()
                    var area = Path()
                    var lastX: CGFloat?
                    for point in trend.points {
                        guard let sample = value(point), sample.isFinite else {
                            if let lastX { area.addLine(to: CGPoint(x: lastX, y: height)) }
                            lastX = nil
                            continue
                        }
                        let location = CGPoint(x: x(point), y: y(sample))
                        if lastX == nil {
                            line.move(to: location)
                            area.move(to: CGPoint(x: location.x, y: height))
                        } else {
                            line.addLine(to: location)
                        }
                        area.addLine(to: location)
                        lastX = location.x
                    }
                    if let lastX { area.addLine(to: CGPoint(x: lastX, y: height)) }
                    context.fill(area, with: .linearGradient(Gradient(colors: [color.opacity(0.24), color.opacity(0.04)]),
                                                            startPoint: .zero, endPoint: CGPoint(x: 0, y: height)))
                    context.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 1.8, lineJoin: .round))
                    if let selected = cursor ?? trend.points.last, let v = value(selected), v.isFinite {
                        let bounds = CGRect(x: x(selected) - 3, y: y(v) - 3, width: 6, height: 6)
                        context.fill(Path(ellipseIn: bounds), with: .color(color))
                    }
                }
                series(metric.accent) { $0.first }
                if metric != .memory { series(secondColor) { $0.second } }
            }
            .overlay {
                if trend.points.isEmpty {
                    Text(metric == .disk ? "暂未取得磁盘读写数据" : "等待采样…").font(.system(size: 12))
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let pt): selection.hover = (pt.x - 3) / max(1, geo.size.width - 6)
                case .ended: selection.hover = nil
                }
            }
        }
    }
}
