import Foundation

public enum CaptureAction: String, CaseIterable, Identifiable, Sendable {
    case region, window, screen, scroll, video, gif, ocr, delay, repeatRegion, pinClipboard

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .region: return "区域截图"
        case .window: return "窗口截图"
        case .screen: return "当前屏截图"
        case .scroll: return "滚动截图"
        case .video: return "屏幕录制"
        case .gif: return "GIF 录制"
        case .ocr: return "文字识别"
        case .delay: return "延时截图"
        case .repeatRegion: return "重复上次区域"
        case .pinClipboard: return "从剪贴板贴图"
        }
    }

    fileprivate var defaultShortcut: CaptureShortcut {
        let key: String
        switch self {
        case .region: key = "F1"
        case .window: key = "F2"
        case .screen: key = "F3"
        case .scroll: key = "F4"
        case .video: key = "F5"
        case .gif: key = "F6"
        case .ocr: key = "F7"
        case .delay: key = "F8"
        case .repeatRegion: key = "F9"
        case .pinClipboard: key = "F10"
        }
        return CaptureShortcut(key: key, modifiers: [])!
    }
}

public struct CaptureShortcut: Hashable, Codable, Sendable {
    public struct Modifiers: OptionSet, Hashable, Codable, Sendable {
        public let rawValue: UInt8
        public init(rawValue: UInt8) { self.rawValue = rawValue }
        public static let control = Self(rawValue: 1 << 0)
        public static let option = Self(rawValue: 1 << 1)
        public static let command = Self(rawValue: 1 << 2)
        public static let shift = Self(rawValue: 1 << 3)
    }

    public let key: String
    public let modifiers: Modifiers

    public static func isFunctionKey(_ key: String) -> Bool {
        guard key.hasPrefix("F"), let number = Int(key.dropFirst()), (1...12).contains(number) else { return false }
        return key == "F\(number)"
    }

    public init?(key: String, modifiers: Modifiers) {
        guard modifiers.isSubset(of: [.control, .option, .command, .shift]) else { return nil }
        let normalized = key.uppercased()
        if Self.isFunctionKey(normalized) {
            self.key = normalized
            self.modifiers = modifiers
            return
        }
        guard key.utf8.count == 1, let byte = key.utf8.first,
              (65...90).contains(byte) || (97...122).contains(byte) || (48...57).contains(byte),
              !modifiers.subtracting(.shift).isEmpty,
              normalized != "Q" || modifiers != .command else { return nil }
        self.key = normalized
        self.modifiers = modifiers
    }

    public var label: String {
        var text = ""
        if modifiers.contains(.control) { text += "⌃" }
        if modifiers.contains(.option) { text += "⌥" }
        if modifiers.contains(.command) { text += "⌘" }
        if modifiers.contains(.shift) { text += "⇧" }
        return text + key
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let key = try values.decode(String.self, forKey: .key)
        let modifiers = try values.decode(Modifiers.self, forKey: .modifiers)
        guard let shortcut = Self(key: key, modifiers: modifiers) else {
            throw DecodingError.dataCorruptedError(forKey: .key, in: values, debugDescription: "无效的快捷键组合")
        }
        self = shortcut
    }
}

public struct CaptureShortcuts: Equatable, Codable, Sendable {
    public struct Conflict: Error, Equatable {
        public let action: CaptureAction
    }

    private static let defaults = Dictionary(uniqueKeysWithValues: CaptureAction.allCases.map { ($0, $0.defaultShortcut) })
    private var overrides: [String: CaptureShortcut] = [:]

    public init() {}

    public subscript(action: CaptureAction) -> CaptureShortcut {
        overrides[action.rawValue] ?? Self.defaults[action]!
    }

    public func action(for shortcut: CaptureShortcut) -> CaptureAction? {
        CaptureAction.allCases.first { self[$0] == shortcut }
    }

    public mutating func assign(_ shortcut: CaptureShortcut, to action: CaptureAction) throws {
        if let owner = self.action(for: shortcut), owner != action {
            throw Conflict(action: owner)
        }
        overrides[action.rawValue] = shortcut == Self.defaults[action] ? nil : shortcut
    }

    public func encode(to encoder: Encoder) throws {
        try overrides.encode(to: encoder)
    }

    public init(from decoder: Decoder) throws {
        overrides = try [String: CaptureShortcut](from: decoder)
        // 先合并全部覆盖项再检查重复，否则互换过的键会和另一项的默认值冲突。
        let actions = CaptureAction.allCases
        guard overrides.keys.allSatisfy({ CaptureAction(rawValue: $0) != nil }),
              Set(actions.map { self[$0] }).count == actions.count else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "快捷键重复或操作未知"))
        }
    }

    // 旧注册始终保留到新键全部可用。恢复默认时，已有组合可以直接换绑到另一个操作。
    public func updateRegistrations<Handle>(
        _ active: inout [CaptureShortcut: Handle],
        actions: [CaptureAction] = CaptureAction.allCases,
        register: (CaptureAction, CaptureShortcut) throws -> Handle,
        unregister: (Handle) -> Void
    ) throws {
        var acquired: [CaptureShortcut: Handle] = [:]
        do {
            for action in actions {
                let shortcut = self[action]
                if active[shortcut] == nil {
                    acquired[shortcut] = try register(action, shortcut)
                }
            }
        } catch {
            acquired.values.forEach(unregister)
            throw error
        }
        let desired = Set(CaptureAction.allCases.map { self[$0] })
        for key in active.keys where !desired.contains(key) {
            if let old = active.removeValue(forKey: key) { unregister(old) }
        }
        active.merge(acquired) { _, new in new }
    }
}
