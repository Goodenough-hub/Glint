import AppKit
import SwiftUI
import GlintCore

// 编辑会话随窗口销毁。拖动过程不写偏好，也不重建真实的状态项。
final class LayoutEditor: ObservableObject {
    let state: AppState
    @Published private(set) var preview: Config?
    private var previous: [Config] = []

    init(state: AppState) {
        self.state = state
    }

    var config: Config { state.config }
    var canUndo: Bool { !previous.isEmpty }

    private func apply(_ next: Config) {
        cancelMove()
        guard next != config else { return }
        objectWillChange.send()
        previous.append(config)
        state.config = next
    }

    func undo() {
        guard preview == nil, let last = previous.popLast() else { return }
        objectWillChange.send()
        state.config = last
    }

    func reset() { apply(Config()) }

    func select(_ preset: Preset) {
        var next = preset.config
        next.compact = config.compact
        next.colorTint = config.colorTint
        apply(next)
    }

    func setStyle(_ key: WritableKeyPath<Config, Bool>, to value: Bool) {
        var next = config
        next[keyPath: key] = value
        apply(next)
    }

    func setVisible(_ visible: Bool, for module: ModuleID) {
        var next = config
        next.setVisible(visible, for: module)
        apply(next)
    }

    func setPlacement(_ placement: Placement, for module: ModuleID) {
        var next = config
        next[module] = placement
        apply(next)
    }

    func previewMove(_ module: ModuleID, to index: Int) {
        var next = config
        next.move(module, to: index)
        if preview != next { preview = next }
    }

    func move(_ module: ModuleID, to index: Int) {
        var next = config
        next.move(module, to: index)
        apply(next)
    }

    func cancelMove() {
        if preview != nil { preview = nil }
    }
}

struct LayoutView: View {
    @ObservedObject var editor: LayoutEditor

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            MenuBarPreview(state: editor.state, config: editor.preview ?? editor.config)
            HStack(alignment: .firstTextBaseline) {
                Text("显示模块").font(.system(size: 15, weight: .semibold))
                Spacer()
                Text("拖动左侧手柄排序，关闭后仅在面板显示")
                    .foregroundStyle(Theme.sub)
                    .font(.system(size: 12))
            }
            .padding(.top, 19)
            .padding(.bottom, 10)
            ModuleRows(editor: editor)
            Label(editor.config.entryCount == 0
                  ? "菜单栏入口已全部隐藏。再次打开 Glint 即可恢复显示。"
                  : "相邻的合并模块共用一个概览入口。点击独立模块可直接查看详情。",
                  systemImage: "info.circle")
                .font(.system(size: 12))
                .foregroundStyle(Theme.sub)
                .padding(.top, 14)
            HStack(spacing: 18) {
                Text("显示样式").font(.system(size: 14, weight: .semibold))
                Spacer()
                style("紧凑排列", icon: "rectangle.compress.vertical", key: \.compact)
                Divider().frame(height: 16)
                style("彩色指标", icon: "drop", key: \.colorTint)
            }
            .padding(.horizontal, 15)
            .frame(height: 52)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.line))
            .padding(.top, 18)
        }
    }

    private func style(_ title: String, icon: String, key: WritableKeyPath<Config, Bool>) -> some View {
        Toggle(isOn: Binding(get: { editor.config[keyPath: key] }, set: { editor.setStyle(key, to: $0) })) {
            HStack(spacing: 7) {
                SymbolIcon(name: icon, size: 14).foregroundStyle(Theme.sub)
                Text(title).font(.system(size: 13))
            }
        }
        .toggleStyle(.switch)
        .controlSize(.small)
    }
}
