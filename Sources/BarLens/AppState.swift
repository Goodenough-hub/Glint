import AppKit
import Combine
import BarLensCore

struct PinInfo: Identifiable, Equatable {
    let id: UUID
    let title: String
    let width: Int
    let height: Int
    let bytes: Int
}

struct PaletteActions {
    var captureRegion: () -> Void = {}
    var captureWindow: () -> Void = {}
    var captureScreen: () -> Void = {}
    var pinFromClipboard: () -> Void = {}
    var openSettings: () -> Void = {}
    var closePanel: () -> Void = {}
    var togglePinPanel: () -> Void = {}
    var closeAllPins: () -> Void = {}
    var closePin: (UUID) -> Void = { _ in }
    var refreshNow: () -> Void = {}
}

final class AppState: ObservableObject {
    @Published var snapshot = MetricSnapshot()
    @Published var processes: [ProcessSample] = []
    @Published var history = History(capacity: 180)
    @Published var hasSample = false
    @Published var page: PanelPage = .home
    @Published var pinned = false
    @Published var pins: [PinInfo] = []
    @Published var barWidth: Int = 0
    @Published var hotkeyError: String?
    @Published var statusNote = "实时数据 · 等待采样"
    @Published var actionNote: String?

    private var actionNoteExpiry = Date.distantPast

    @Published var config: Config {
        didSet {
            guard oldValue != config else { return }
            saveConfig()
            onConfigChange?(config)
        }
    }

    var onConfigChange: ((Config) -> Void)?
    var actions = PaletteActions()

    private let defaults = UserDefaults.standard
    private static let configKey = "barlens.config"

    init() {
        if let data = defaults.data(forKey: Self.configKey),
           let saved = try? JSONDecoder().decode(Config.self, from: data) {
            config = saved
        } else {
            config = Config()
        }
    }

    func saveConfig() {
        if let data = try? JSONEncoder().encode(config) {
            defaults.set(data, forKey: Self.configKey)
        }
    }

    func setPlacement(_ placement: Placement, for module: ModuleID) {
        var next = config
        next[module] = placement
        config = next
    }

    func applyPreset(_ preset: Preset) {
        var next = preset.config
        next.compact = config.compact
        next.colorTint = config.colorTint
        config = next
    }

    func postNote(_ text: String) {
        actionNote = text
        actionNoteExpiry = Date().addingTimeInterval(4)
    }

    var displayNote: String {
        actionNote ?? statusNote
    }

    func applySnapshot(_ snapshot: MetricSnapshot) {
        if actionNote != nil && Date() >= actionNoteExpiry {
            actionNote = nil
        }
        self.snapshot = snapshot
        hasSample = true
        history.append(
            cpuUser: snapshot.cpu.user,
            cpuSystem: snapshot.cpu.system,
            memUsed: snapshot.memory.usedRatio * 100,
            netDown: snapshot.network.downPerSecond,
            netUp: snapshot.network.upPerSecond
        )
        statusNote = "实时数据 · \(DurationFormat.clock(snapshot.sampledAt)) 采样"
    }

    func updateProcesses(_ samples: [ProcessSample]) {
        processes = samples
    }

    func updatePins(_ pins: [PinInfo]) {
        self.pins = pins
    }

    var footerStatus: String {
        if pinned { return "已固定 · Esc 收起" }
        return "数据来自本机 · Esc 收起"
    }
}
