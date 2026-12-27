import AppKit
import GlintCore
import SwiftUI

struct ShortcutSettingsView: View {
    @ObservedObject var state: AppState
    @ObservedObject var hotKeys: HotKeyCenter

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            SettingsGroup("全局快捷键") {
                ForEach(CaptureAction.allCases) { action in
                    if action != CaptureAction.allCases.first { Divider() }
                    SettingRow(action == .video ? "屏幕录制 · MP4" : action.title) {
                        shortcutButton(for: action)
                    }
                }
            }
            let warning = hotKeys.editor.warning ?? state.hotkeyError
            Text(warning ?? "点右侧按键开始录入。可直接按 F1–F12，或用 ⌘、⌥、⌃ 搭配 A–Z 或 0–9，可加 ⇧。按 Esc 取消。")
                .font(.system(size: 12))
                .foregroundStyle(warning == nil ? Theme.sub : Theme.sys)
                .fixedSize(horizontal: false, vertical: true)
        }
        .onDisappear { hotKeys.cancelRecording() }
    }

    private func shortcutButton(for action: CaptureAction) -> some View {
        let recording = hotKeys.editor.action == action
        let failure = hotKeys.failure(for: action)
        let label = state.shortcuts[action] ?? hotKeys.label(for: action)
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        return Button {
            if let window = NSApp.keyWindow { hotKeys.toggleRecording(action, in: window) }
        } label: {
            Text(recording ? "请按组合键…" : label)
                .font(.system(size: recording ? 12 : 14, weight: .medium))
                .foregroundStyle(recording ? Theme.key : failure == nil ? Theme.front : Theme.warn)
                .frame(width: 98, height: 28)
                .background(recording ? Theme.tint : Theme.face, in: shape)
                .overlay(shape.strokeBorder(recording ? Theme.ok : Theme.line))
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("设置\(action.title)快捷键")
        .accessibilityValue(recording ? "请按组合键" : label)
        .help(failure ?? (recording ? "再次点按或按 Esc 取消" : "修改「\(action.title)」快捷键"))
    }
}
