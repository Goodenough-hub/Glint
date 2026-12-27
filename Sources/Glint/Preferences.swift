import Combine
import Foundation
import GlintCore

// 各页独立保存，避免重置某一页时覆盖布局、快捷键或其他偏好。
final class Preferences: ObservableObject {
    @Published var general: GeneralPreferences {
        didSet {
            guard general != oldValue else { return }
            save(general, key: "glint.general")
            onGeneralChange?(oldValue, general)
        }
    }
    @Published var monitor: MonitorPreferences {
        didSet {
            guard monitor != oldValue else { return }
            save(monitor, key: "glint.monitor")
            onMonitorChange?(monitor)
        }
    }
    @Published var capture: CapturePreferences {
        didSet {
            if capture != oldValue { save(capture, key: "glint.capture") }
        }
    }
    @Published var pin: PinPreferences {
        didSet {
            guard pin != oldValue else { return }
            save(pin, key: "glint.pin")
            onPinChange?(pin)
        }
    }

    var onGeneralChange: ((GeneralPreferences, GeneralPreferences) -> Void)?
    var onMonitorChange: ((MonitorPreferences) -> Void)?
    var onPinChange: ((PinPreferences) -> Void)?

    init() {
        general = Self.load("glint.general") ?? GeneralPreferences()
        monitor = Self.load("glint.monitor") ?? MonitorPreferences()
        capture = Self.load("glint.capture") ?? CapturePreferences()
        pin = Self.load("glint.pin") ?? PinPreferences()
    }

    private static func load<Value: Decodable>(_ key: String) -> Value? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(Value.self, from: data)
    }

    private func save<Value: Encodable>(_ value: Value, key: String) {
        if let data = try? JSONEncoder().encode(value) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}
