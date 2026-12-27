import Foundation

public struct ShortcutEditor: Sendable {
    public private(set) var action: CaptureAction?
    public private(set) var warning: String?

    public init() {}

    public mutating func toggle(_ target: CaptureAction) {
        action = action == target ? nil : target
        warning = nil
    }

    public mutating func record(
        _ shortcut: CaptureShortcut?, in shortcuts: CaptureShortcuts,
        apply: (CaptureShortcuts, [CaptureAction]) throws -> Void
    ) {
        guard let action else { return }
        guard let shortcut else {
            warning = "请按 F1–F12，或用 ⌃、⌥、⌘ 搭配字母或数字，可加 ⇧。⌘Q 用于退出。按 Esc 取消。"
            return
        }
        do {
            var updated = shortcuts
            try updated.assign(shortcut, to: action)
            try apply(updated, [action])
            self = Self()
        } catch let conflict as CaptureShortcuts.Conflict {
            warning = "\(shortcut.label) 已用于「\(conflict.action.title)」，请换一个组合。"
        } catch {
            warning = "\(error.localizedDescription)。原快捷键未变，请换一个组合或按 Esc 取消。"
        }
    }

    public mutating func reset(apply: (CaptureShortcuts, [CaptureAction]) throws -> Void) {
        self = Self()
        do {
            try apply(CaptureShortcuts(), CaptureAction.allCases)
        } catch {
            warning = "无法恢复默认快捷键：\(error.localizedDescription)。原快捷键未变。"
        }
    }
}
