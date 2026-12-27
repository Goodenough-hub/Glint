import AppKit
import GlintCore
import SwiftUI

struct MenuBarPreview: View {
    @ObservedObject var state: AppState
    @ObservedObject private var preferences: Preferences
    let config: Config

    init(state: AppState, config: Config) {
        self.state = state
        self.preferences = state.preferences
        self.config = config
    }

    var body: some View {
        let entries = config.menuEntries
        let outline = RoundedRectangle(cornerRadius: 13, style: .continuous)
        VStack(spacing: 0) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 9) {
                    Image(systemName: "apple.logo").font(.system(size: 14))
                    Text("Glint").fontWeight(.semibold)
                    Spacer(minLength: 0)
                    items(entries)
                    Image(systemName: "wifi")
                    Image(systemName: "switch.2")
                    Text(state.snapshot.sampledAt, format: .dateTime.hour().minute())
                        .monospacedDigit()
                }
                ScrollView(.horizontal) {
                    items(entries).frame(height: 37)
                }
                .defaultScrollAnchor(.trailing)
            }
            .foregroundStyle(Theme.front)
            .padding(.horizontal, 15)
            .frame(height: 37)
            .background(Color.glint(light: 0xF5FFFE, dark: 0x17272B, alpha: 0.90)
                .shadow(color: .black.opacity(0.12), radius: 2, y: 1))

            Spacer(minLength: 0)
            HStack {
                Text(state.hasSample ? "菜单栏预览 · 本机数据" : "菜单栏预览 · 等待采样")
                Spacer()
                if entries.isEmpty {
                    Text("未显示任何模块")
                } else {
                    Text("\(config.barModuleCount) 个模块 · \(entries.count) 个位置")
                }
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.5), radius: 2, y: 1)
            .padding(.horizontal, 15)
            .padding(.bottom, 12)
        }
        .font(.system(size: 12, weight: .medium))
        .frame(height: 132)
        .background(PreviewLandscape())
        .clipShape(outline)
        .overlay(outline.strokeBorder(.primary.opacity(0.08)))
    }

    private func items(_ entries: [MenuEntry]) -> some View {
        HStack(spacing: 9) {
            ForEach(entries) { entry in
                PreviewStatusItem(
                    entry: entry, snapshot: state.snapshot, history: state.history,
                    config: config, monitor: preferences.monitor
                )
                .fixedSize()
                .accessibilityLabel(entry.modules.map(\.title).joined(separator: "、"))
            }
        }
    }
}

private struct PreviewStatusItem: NSViewRepresentable {
    let entry: MenuEntry
    let snapshot: MetricSnapshot
    let history: History
    let config: Config
    let monitor: MonitorPreferences

    func makeNSView(context: Context) -> StatusItemView {
        StatusItemView(entry: entry)
    }

    func updateNSView(_ view: StatusItemView, context: Context) {
        view.update(entry: entry, snapshot: snapshot, history: history, config: config,
                    isExpanded: false, monitor: monitor)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: StatusItemView, context: Context) -> CGSize? {
        nsView.intrinsicContentSize
    }
}

struct PreviewLandscape: View {
    var body: some View {
        Canvas { context, size in
            let sun = CGPoint(x: size.width * 457 / 680, y: size.height * 72 / 155)
            let glow = Color.glint(light: 0xFFF1BD, dark: 0xFFD99A, alpha: 0.78)
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(
                Gradient(colors: [glow, glow.opacity(0)]), center: sun, startRadius: 0, endRadius: size.width / 3
            ))
            context.fill(Path(ellipseIn: CGRect(x: sun.x - 14, y: sun.y - 14, width: 28, height: 28)),
                         with: .color(Color(nsColor: NSColor(hex: 0xFFFADC))))
            context.scaleBy(x: size.width / 680, y: size.height / 155)
            for (path, color) in Self.ridges {
                context.fill(path, with: .color(color))
            }
        }
        .background(LinearGradient(
            colors: [.glint(light: 0xA9D9E1, dark: 0x23475E), .glint(light: 0xFCE5C9, dark: 0xA18482)],
            startPoint: .topLeading, endPoint: .bottomTrailing
        ))
        .accessibilityHidden(true)
    }

    // 山脊沿用原型的 680 × 155 坐标，窗口缩放时只需变换画布。
    private static let ridges: [(Path, Color)] = [
        (ridge((0, 68), (77, 75), (98, 69), (123, 73), (159, 63), (186, 65), (198, 61),
               (239, 70), (248, 68), (302, 82), (319, 81), (354, 91), (394, 85), (437, 98),
               (505, 86), (534, 89), (609, 63), (680, 52)), .glint(light: 0x87ACA8, dark: 0x56777C, alpha: 0.75)),
        (ridge((0, 59), (33, 68), (40, 67), (84, 80), (120, 74), (165, 84), (189, 81),
               (245, 93), (263, 90), (310, 94), (367, 107), (470, 99), (552, 81), (580, 79),
               (639, 61), (680, 69)), .glint(light: 0x6E9D97, dark: 0x41646B)),
        (ridge((0, 83), (68, 78), (131, 89), (198, 105), (257, 108), (333, 116), (428, 109),
               (512, 99), (555, 89), (617, 75), (680, 70)), .glint(light: 0x508884, dark: 0x31525E)),
        (ridge((0, 69), (68, 87), (91, 87), (183, 108), (234, 113), (313, 129), (431, 117),
               (496, 103), (523, 106), (579, 91), (612, 91), (680, 76)), .glint(light: 0x407875, dark: 0x254956)),
        (ridge((0, 86), (110, 106), (236, 114), (344, 131), (438, 121), (516, 110), (680, 86)),
         .glint(light: 0x20575A, dark: 0x163945)),
        (ridge((0, 107), (95, 120), (172, 132), (256, 144), (318, 146), (470, 137), (597, 113), (680, 106)),
         .glint(light: 0x103A40, dark: 0x0E2934)),
    ]

    private static func ridge(_ points: (CGFloat, CGFloat)...) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 0, y: 155))
        for (x, y) in points {
            path.addLine(to: CGPoint(x: x, y: y))
        }
        path.addLine(to: CGPoint(x: 680, y: 155))
        path.closeSubpath()
        return path
    }
}
