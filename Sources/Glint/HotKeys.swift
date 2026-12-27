import AppKit
import Carbon.HIToolbox
import Combine
import GlintCore

// Carbon 按物理键位注册；录入时也用相同的键位表，不受输入法和 Option 生成字符影响。
private let keyCodes: [String: Int] = [
    "A": kVK_ANSI_A, "B": kVK_ANSI_B, "C": kVK_ANSI_C, "D": kVK_ANSI_D, "E": kVK_ANSI_E,
    "F": kVK_ANSI_F, "G": kVK_ANSI_G, "H": kVK_ANSI_H, "I": kVK_ANSI_I, "J": kVK_ANSI_J,
    "K": kVK_ANSI_K, "L": kVK_ANSI_L, "M": kVK_ANSI_M, "N": kVK_ANSI_N, "O": kVK_ANSI_O,
    "P": kVK_ANSI_P, "Q": kVK_ANSI_Q, "R": kVK_ANSI_R, "S": kVK_ANSI_S, "T": kVK_ANSI_T,
    "U": kVK_ANSI_U, "V": kVK_ANSI_V, "W": kVK_ANSI_W, "X": kVK_ANSI_X, "Y": kVK_ANSI_Y,
    "Z": kVK_ANSI_Z, "0": kVK_ANSI_0, "1": kVK_ANSI_1, "2": kVK_ANSI_2, "3": kVK_ANSI_3,
    "4": kVK_ANSI_4, "5": kVK_ANSI_5, "6": kVK_ANSI_6, "7": kVK_ANSI_7, "8": kVK_ANSI_8,
    "9": kVK_ANSI_9,
    "F1": kVK_F1, "F2": kVK_F2, "F3": kVK_F3, "F4": kVK_F4, "F5": kVK_F5, "F6": kVK_F6,
    "F7": kVK_F7, "F8": kVK_F8, "F9": kVK_F9, "F10": kVK_F10, "F11": kVK_F11, "F12": kVK_F12,
]

private let functionKeyScalars: [String: Int] = [
    "F1": NSF1FunctionKey, "F2": NSF2FunctionKey, "F3": NSF3FunctionKey, "F4": NSF4FunctionKey,
    "F5": NSF5FunctionKey, "F6": NSF6FunctionKey, "F7": NSF7FunctionKey, "F8": NSF8FunctionKey,
    "F9": NSF9FunctionKey, "F10": NSF10FunctionKey, "F11": NSF11FunctionKey, "F12": NSF12FunctionKey,
]

extension CaptureShortcut {
    init?(event: NSEvent) {
        guard let key = keyCodes.first(where: { $0.value == Int(event.keyCode) })?.key else { return nil }
        // 系统在按下 F1–F12 时会自动置位 .function；普通字母/数字搭配 fn 仍拒收。
        if !Self.isFunctionKey(key), event.modifierFlags.contains(.function) { return nil }
        var modifiers: Modifiers = []
        if event.modifierFlags.contains(.control) { modifiers.insert(.control) }
        if event.modifierFlags.contains(.option) { modifiers.insert(.option) }
        if event.modifierFlags.contains(.command) { modifiers.insert(.command) }
        if event.modifierFlags.contains(.shift) { modifiers.insert(.shift) }
        self.init(key: key, modifiers: modifiers)
    }

    fileprivate var carbonModifiers: UInt32 {
        var flags: UInt32 = 0
        if modifiers.contains(.control) { flags |= UInt32(controlKey) }
        if modifiers.contains(.option) { flags |= UInt32(optionKey) }
        if modifiers.contains(.command) { flags |= UInt32(cmdKey) }
        if modifiers.contains(.shift) { flags |= UInt32(shiftKey) }
        return flags
    }

    fileprivate var menuModifiers: NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if modifiers.contains(.control) { flags.insert(.control) }
        if modifiers.contains(.option) { flags.insert(.option) }
        if modifiers.contains(.command) { flags.insert(.command) }
        if modifiers.contains(.shift) { flags.insert(.shift) }
        return flags
    }
}

final class HotKeyCenter: ObservableObject {
    private struct Registration {
        let id: UInt32
        let reference: EventHotKeyRef
    }

    private struct RegistrationError: LocalizedError {
        let action: CaptureAction
        let shortcut: CaptureShortcut
        let status: OSStatus

        var errorDescription: String? {
            let reason = status == OSStatus(eventHotKeyExistsErr) ? "已被系统或其他应用占用" : "注册失败（状态 \(status)）"
            return "\(action.title) \(shortcut.label) \(reason)"
        }
    }

    private static let signature: OSType = 0x474C4E54 // GLNT
    private static let defaultsKey = "glint.hotkeys"
    private var active: [CaptureShortcut: Registration] = [:]
    private var nextID: UInt32 = 0
    private var handler: EventHandlerRef?
    private var keyMonitor: Any?
    private var focusObserver: AnyCancellable?
    @Published private(set) var editor = ShortcutEditor() {
        didSet {
            if editor.action == nil {
                if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
                keyMonitor = nil
                focusObserver = nil
            }
        }
    }
    private var failures: [CaptureAction: String] = [:]
    private var shortcuts: CaptureShortcuts
    var onAction: ((CaptureAction) -> Void)?
    var onChange: (() -> Void)?

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.defaultsKey),
           let saved = try? JSONDecoder().decode(CaptureShortcuts.self, from: data) {
            shortcuts = saved
        } else {
            shortcuts = CaptureShortcuts()
        }
    }

    deinit { unregister() }

    var errorMessage: String? {
        failures.isEmpty ? nil : CaptureAction.allCases.compactMap { failures[$0] }.joined(separator: "；")
    }

    func label(for action: CaptureAction) -> String { shortcuts[action].label }

    func menuKey(for action: CaptureAction) -> (String, NSEvent.ModifierFlags) {
        let shortcut = shortcuts[action]
        if let scalar = functionKeyScalars[shortcut.key], let unicode = UnicodeScalar(scalar) {
            return (String(unicode), shortcut.menuModifiers)
        }
        return (shortcut.key.lowercased(), shortcut.menuModifiers)
    }

    func registerDefaults() {
        failures.removeAll()
        for action in CaptureAction.allCases where active[shortcuts[action]] == nil {
            let shortcut = shortcuts[action]
            do {
                active[shortcut] = try register(action, shortcut)
            } catch {
                failures[action] = error.localizedDescription
            }
        }
        onChange?()
    }

    func unregister() {
        cancelRecording()
        for registration in active.values { UnregisterEventHotKey(registration.reference) }
        active.removeAll()
        failures.removeAll()
        if let handler {
            RemoveEventHandler(handler)
            self.handler = nil
        }
    }

    var isRecording: Bool { editor.action != nil }

    func failure(for action: CaptureAction) -> String? { failures[action] }

    func toggleRecording(_ action: CaptureAction, in window: NSWindow) {
        guard window.isKeyWindow else { return }
        editor.toggle(action)
        guard isRecording, keyMonitor == nil else { return }
        let notifications = NotificationCenter.default
        focusObserver = notifications.publisher(for: NSWindow.didResignKeyNotification, object: window)
            .merge(with: notifications.publisher(for: NSWindow.willCloseNotification, object: window))
            .sink { [weak self] _ in self?.cancelRecording() }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self, weak window] event in
            guard let window, window.isKeyWindow, event.window == nil || event.window === window else { return event }
            return self?.recordKeyEvent(event) == true ? nil : event
        }
    }

    func cancelRecording() {
        if isRecording || editor.warning != nil { editor = ShortcutEditor() }
    }

    func recordKeyEvent(_ event: NSEvent) -> Bool {
        guard isRecording, event.type == .keyDown else { return false }
        if event.isARepeat { return true }
        switch Int(event.keyCode) {
        case kVK_Escape, kVK_Tab:
            cancelRecording()
            return Int(event.keyCode) == kVK_Escape
        default:
            editor.record(CaptureShortcut(event: event), in: shortcuts, apply: apply)
            return true
        }
    }

    func resetShortcuts() {
        editor.reset(apply: apply)
    }

    private func apply(_ updated: CaptureShortcuts, actions: [CaptureAction]) throws {
        let data = try JSONEncoder().encode(updated)
        try updated.updateRegistrations(&active, actions: actions, register: register) {
            UnregisterEventHotKey($0.reference)
        }
        shortcuts = updated
        for action in actions { failures[action] = nil }
        UserDefaults.standard.set(data, forKey: Self.defaultsKey)
        onChange?()
    }

    private func register(_ action: CaptureAction, _ shortcut: CaptureShortcut) throws -> Registration {
        let handlerStatus = installHandlerIfNeeded()
        guard handlerStatus == noErr else {
            throw RegistrationError(action: action, shortcut: shortcut, status: handlerStatus)
        }
        nextID &+= 1
        let id = EventHotKeyID(signature: Self.signature, id: nextID)
        var reference: EventHotKeyRef?
        // 非独占注册即使遇到已被占用的键也可能成功，导致换绑后收不到事件。
        let status = RegisterEventHotKey(UInt32(keyCodes[shortcut.key]!), shortcut.carbonModifiers, id,
                                         GetApplicationEventTarget(), UInt32(kEventHotKeyExclusive), &reference)
        guard status == noErr, let reference else {
            throw RegistrationError(action: action, shortcut: shortcut, status: status)
        }
        return Registration(id: id.id, reference: reference)
    }

    private func pressed(_ id: UInt32) {
        guard let shortcut = active.first(where: { $0.value.id == id })?.key else { return }
        // 保留原有注册，编辑时把按键交给录入框，而不是执行捕获。
        if isRecording {
            editor.record(shortcut, in: shortcuts, apply: apply)
            return
        }
        if let action = shortcuts.action(for: shortcut) {
            onAction?(action)
        }
    }

    private func installHandlerIfNeeded() -> OSStatus {
        guard handler == nil else { return noErr }
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let userData = Unmanaged.passUnretained(self).toOpaque()
        return InstallEventHandler(GetApplicationEventTarget(), { _, event, userData -> OSStatus in
            guard let event, let userData else { return OSStatus(eventNotHandledErr) }
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID
            )
            guard status == noErr, hotKeyID.signature == HotKeyCenter.signature else {
                return OSStatus(eventNotHandledErr)
            }
            let center = Unmanaged<HotKeyCenter>.fromOpaque(userData).takeUnretainedValue()
            let id = hotKeyID.id
            DispatchQueue.main.async { [weak center] in center?.pressed(id) }
            return noErr
        }, 1, &eventType, userData, &handler)
    }
}
