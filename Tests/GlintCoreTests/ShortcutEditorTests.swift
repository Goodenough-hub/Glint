import Foundation
import Testing
@testable import GlintCore

@Suite struct ShortcutEditorTests {
    private struct Occupied: LocalizedError {
        var errorDescription: String? { "已被系统占用" }
    }

    @Test func invalidAndDuplicateKeysKeepListeningUntilAValidKeyIsSaved() throws {
        var editor = ShortcutEditor()
        let current = CaptureShortcuts()
        editor.toggle(.window)
        editor.record(nil, in: current) { _, _ in Issue.record("无效按键不应注册") }
        #expect(editor.action == .window)
        #expect(editor.warning != nil)
        editor.record(current[.region], in: current) { _, _ in Issue.record("重复按键不应注册") }
        #expect(editor.action == .window)
        #expect(editor.warning?.contains(CaptureAction.region.title) == true)
        #expect(editor.warning?.contains(current[.region].label) == true)

        let next = try #require(CaptureShortcut(key: "2", modifiers: [.option, .control]))
        var saved = current
        editor.record(next, in: current) { updated, actions in
            #expect(actions == [.window])
            saved = updated
        }
        #expect(saved[.window] == next)
        #expect(saved[.region] == current[.region])
        #expect(editor.action == nil)
        #expect(editor.warning == nil)
    }

    @Test func switchingAndCancellingDoNotSave() {
        var editor = ShortcutEditor()
        let current = CaptureShortcuts()
        editor.toggle(.window)
        editor.record(current[.window], in: current) { _, _ in throw Occupied() }
        #expect(editor.warning?.contains("已被系统占用") == true)
        #expect(editor.action == .window)
        editor.toggle(.region)
        #expect(editor.warning == nil)
        #expect(editor.action == .region)
        editor.toggle(.region)
        #expect(editor.action == nil)
        editor.record(current[.region], in: current) { _, _ in Issue.record("取消后不应注册") }
    }

    @Test func resetStopsListeningAndReportsRegistrationFailure() {
        var editor = ShortcutEditor()
        editor.toggle(.pinClipboard)
        editor.reset { updated, actions in
            #expect(updated == CaptureShortcuts())
            #expect(actions == CaptureAction.allCases)
            throw Occupied()
        }
        #expect(editor.action == nil)
        #expect(editor.warning?.contains("已被系统占用") == true)
        editor.reset { _, _ in }
        #expect(editor.warning == nil)
    }
}
