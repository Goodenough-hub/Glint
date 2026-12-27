import Foundation
import Testing
@testable import GlintCore

@Suite struct CaptureActionTests {
    @Test func allActionsHaveStableUniqueDefaults() {
        let actions = CaptureAction.allCases
        #expect(actions == [.region, .window, .screen, .scroll, .video, .gif, .ocr, .delay, .repeatRegion, .pinClipboard])
        #expect(actions.map(\.id) == actions.map(\.rawValue))
        #expect(Set(actions.map(\.title)).count == actions.count)
        let shortcuts = CaptureShortcuts()
        #expect(actions.map { shortcuts[$0].label } == [
            "F1", "F2", "F3", "F4", "F5", "F6", "F7", "F8", "F9", "F10",
        ])
    }

    @Test func rejectsUnusableKeysAndModifiers() {
        for key in ["", " ", "AA", "Ａ", "中", "1\n", "ß", ",", "F0", "F01", "F13", "F1 "] {
            #expect(CaptureShortcut(key: key, modifiers: .option) == nil)
        }
        #expect(CaptureShortcut(key: "A", modifiers: []) == nil)
        #expect(CaptureShortcut(key: "A", modifiers: .shift) == nil)
        #expect(CaptureShortcut(key: "A", modifiers: .init(rawValue: 255)) == nil)
        #expect(CaptureShortcut(key: "q", modifiers: .command) == nil)
        #expect(CaptureShortcut(key: "0", modifiers: [.control, .shift])?.label == "⌃⇧0")
        #expect(CaptureShortcut(key: "f1", modifiers: [])?.label == "F1")
        #expect(CaptureShortcut(key: "F12", modifiers: [.shift])?.label == "⇧F12")
        #expect(CaptureShortcut(key: "F1", modifiers: .init(rawValue: 255)) == nil)
    }

    @Test func rejectsDuplicatesWithoutReplacingEitherBinding() throws {
        var shortcuts = CaptureShortcuts()
        let shortcut = try #require(CaptureShortcut(key: "f1", modifiers: []))
        try shortcuts.assign(shortcut, to: .region)
        #expect(throws: CaptureShortcuts.Conflict(action: .region)) {
            try shortcuts.assign(shortcut, to: .window)
        }
        #expect(shortcuts == CaptureShortcuts())
        let different = try #require(CaptureShortcut(key: "S", modifiers: [.control, .option]))
        try shortcuts.assign(different, to: .window)
        #expect(shortcuts[.window].label == "⌃⌥S")
    }

    @Test func roundTripsSwappedKeysAndRestoresDefaults() throws {
        var shortcuts = CaptureShortcuts()
        let original = shortcuts[.region]
        let other = shortcuts[.window]
        try shortcuts.assign(#require(CaptureShortcut(key: "8", modifiers: .control)), to: .region)
        try shortcuts.assign(original, to: .window)
        try shortcuts.assign(other, to: .region)
        let data = try JSONEncoder().encode(shortcuts)
        let saved = try JSONDecoder().decode(CaptureShortcuts.self, from: data)
        #expect(saved[.region] == other)
        #expect(saved[.window] == original)
        #expect(saved[.pinClipboard].label == "F10")
        #expect(saved == shortcuts)
        #expect(saved.action(for: original) == .window)
        var active = Dictionary(uniqueKeysWithValues: CaptureAction.allCases.map { (saved[$0], saved[$0].label) })
        let previous = active
        try CaptureShortcuts().updateRegistrations(&active, register: { _, shortcut in
            Issue.record("无需重新注册 \(shortcut.label)")
            return shortcut.label
        }, unregister: { _ in Issue.record("无需注销已有键位") })
        #expect(active == previous)
    }

    @Test func changingOneKeyDoesNotRetryAnUnrelatedSystemConflict() throws {
        var shortcuts = CaptureShortcuts()
        let old = shortcuts[.region]
        let new = try #require(CaptureShortcut(key: "8", modifiers: .option))
        var active = [old: old.label]
        try shortcuts.assign(new, to: .region)
        var released: [String] = []
        try shortcuts.updateRegistrations(&active, actions: [.region], register: { _, shortcut in
            shortcut.label
        }, unregister: { released.append($0) })
        #expect(released == [old.label])
        #expect(active == [new: new.label])
    }

    @Test func decodingValidatesStoredOverridesAgainstDefaults() throws {
        let shortcut = try #require(CaptureShortcut(key: "4", modifiers: .command))
        let data = try JSONEncoder().encode(["window": shortcut])
        let shortcuts = try JSONDecoder().decode(CaptureShortcuts.self, from: data)
        #expect(shortcuts[.window] == shortcut)
        #expect(shortcuts[.region].label == "F1")
        let duplicate = try JSONEncoder().encode(["window": shortcuts[.region]])
        #expect(throws: (any Error).self) { try JSONDecoder().decode(CaptureShortcuts.self, from: duplicate) }
        for invalid in [#"{"region":{"key":"Z","modifiers":0}}"#, #"{"region":{"key":"ZZ","modifiers":1}}"#, "[]"] {
            #expect(throws: (any Error).self) {
                try JSONDecoder().decode(CaptureShortcuts.self, from: Data(invalid.utf8))
            }
        }
    }

    @Test func failedResetReleasesOnlyNewlyAcquiredKeys() throws {
        enum SystemConflict: Error, Equatable { case occupied }
        let defaults = CaptureShortcuts()
        var current = defaults
        try current.assign(#require(CaptureShortcut(key: "9", modifiers: .command)), to: .region)
        try current.assign(#require(CaptureShortcut(key: "8", modifiers: .command)), to: .window)
        var active = Dictionary(uniqueKeysWithValues: CaptureAction.allCases.map { (current[$0], current[$0].label) })
        let previous = active
        var released: [String] = []
        #expect(throws: SystemConflict.occupied) {
            try defaults.updateRegistrations(&active, register: { action, shortcut in
                if action == .window { throw SystemConflict.occupied }
                return shortcut.label
            }, unregister: { released.append($0) })
        }
        #expect(active == previous)
        #expect(released == ["F1"])
        released.removeAll()
        try defaults.updateRegistrations(&active, register: { _, shortcut in shortcut.label }, unregister: { released.append($0) })
        #expect(Set(released) == ["⌘9", "⌘8"])
        #expect(active.count == CaptureAction.allCases.count)
        #expect(active[defaults[.window]] == "F2")
    }
}
