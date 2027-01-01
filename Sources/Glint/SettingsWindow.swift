import AppKit
import SwiftUI
import GlintCore

enum SettingsPage: String {
    case dashboard = "资源概览"
    case general = "通用设置"
    case layout = "菜单栏布局"
    case monitor = "系统监控"
    case capture = "截图与录屏"
    case pin = "贴图"
    case shortcuts = "快捷键"
    case about = "关于 Glint"

    var symbol: String {
        switch self {
        case .dashboard: "square.grid.2x2"
        case .general: "gearshape"
        case .layout: "menubar.rectangle"
        case .monitor: "waveform.path.ecg"
        case .capture: "camera"
        case .pin: "pin"
        case .shortcuts: "keyboard"
        case .about: "info.circle"
        }
    }
}

final class SettingsWindow: NSWindow {
    private let session: SettingsSession
    private let editor: LayoutEditor
    private let hotKeys: HotKeyCenter

    var onMonitorChange: (() -> Void)? {
        get { session.onMonitorChange }
        set { session.onMonitorChange = newValue }
    }

    var visibleMetric: MonitorPreferences.HomeCard? {
        guard page == .dashboard, isVisible, !isMiniaturized, occlusionState.contains(.visible) else { return nil }
        return session.metric
    }

    var page: SettingsPage {
        get { session.page }
        set { session.navigate(newValue) }
    }

    init(state: AppState, hotKeys: HotKeyCenter, page: SettingsPage) {
        session = SettingsSession(page: page)
        editor = LayoutEditor(state: state)
        self.hotKeys = hotKeys
        let height = page == .dashboard ? min(816, (NSScreen.main?.visibleFrame.height ?? 848) - 32) : 696
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 940, height: max(584, height)),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        title = "Glint · 偏好设置"
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isReleasedWhenClosed = false
        isRestorable = false
        let hosting = NSHostingView(rootView: SettingsView(session: session, editor: editor, hotKeys: hotKeys))
        hosting.sizingOptions = []
        contentView = hosting
        minSize = NSSize(width: 816, height: 584)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if hotKeys.isRecording { return hotKeys.recordKeyEvent(event) }
        guard event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command else {
            return super.performKeyEquivalent(with: event)
        }
        switch event.charactersIgnoringModifiers {
        case "w": performClose(nil)
        case "z" where page == .layout: editor.undo()
        case "q": NSApp.terminate(nil)
        default:
            // 菜单栏应用没有标准「编辑」菜单，由搜索框的文本编辑器处理快捷键。
            guard page == .dashboard, let text = firstResponder as? NSTextView, text.isFieldEditor else {
                return super.performKeyEquivalent(with: event)
            }
            switch event.charactersIgnoringModifiers {
            case "a": text.selectAll(nil)
            case "c": text.copy(nil)
            case "x": text.cut(nil)
            case "v": text.pasteAsPlainText(nil)
            case "z": text.undoManager?.undo()
            default: return super.performKeyEquivalent(with: event)
            }
        }
        return true
    }
}

private final class SettingsSession: ObservableObject {
    @Published private(set) var page: SettingsPage
    @Published var metric: MonitorPreferences.HomeCard = .cpu {
        didSet { if metric != oldValue { onMonitorChange?() } }
    }
    var onMonitorChange: (() -> Void)?
    let login = LoginItem()

    init(page: SettingsPage) { self.page = page }

    func navigate(_ next: SettingsPage) {
        guard next != page else { return }
        page = next
        onMonitorChange?()
    }
}

private struct SettingsView: View {
    @ObservedObject var session: SettingsSession
    @ObservedObject var editor: LayoutEditor
    let hotKeys: HotKeyCenter

    private var preferences: Preferences { editor.state.preferences }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            VStack(spacing: 0) {
                header.padding(.horizontal, 26).frame(height: session.page == .dashboard ? 62 : 72)
                if session.page == .dashboard {
                    ResourceTabs(state: editor.state, selection: $session.metric)
                        .frame(maxWidth: 844)
                        .padding(.horizontal, 26)
                        .padding(.bottom, 12)
                    content.id(session.metric)
                        .frame(maxWidth: 844, alignment: .leading)
                        .padding(.horizontal, 26)
                        .padding(.bottom, 16)
                } else {
                    ScrollView {
                        content
                            .frame(maxWidth: 844, alignment: .leading)
                            .padding(.horizontal, 26)
                            .padding(.bottom, 22)
                            .frame(maxWidth: .infinity)
                    }
                    .id(session.page)
                }
            }
        }
        .background(Color.glint(light: 0xFAFBFA, dark: 0x1E2827))
        .foregroundStyle(Theme.front)
        .tint(Theme.ok)
        .ignoresSafeArea()
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 11) {
                GlintMark(size: 40)
                Text("Glint").font(.system(size: 23, weight: .semibold))
            }
            .padding(.leading, 8)
            .padding(.bottom, 8)
            route(.dashboard)
            sidebarGroup("通用")
            route(.general)
            route(.layout)
            sidebarGroup("功能设置")
            route(.monitor)
            route(.capture)
            route(.pin)
            route(.shortcuts)
            Spacer()
            Divider().padding(.bottom, 8)
            route(.about)
        }
        .padding(.horizontal, 14)
        .padding(.top, 54)
        .padding(.bottom, 22)
        .frame(width: 196)
        .background(Color.glint(light: 0xEBF2EF, dark: 0x202F2E))
    }

    private func sidebarGroup(_ name: String) -> some View {
        Text(name).foregroundStyle(Theme.sub).font(.system(size: 12, weight: .medium))
            .padding(.leading, 10).padding(.top, 10).padding(.bottom, 4)
    }

    private func route(_ page: SettingsPage) -> some View {
        let selected = session.page == page
        return HoverButton(action: { session.navigate(page) },
                           baseBackground: selected ? Theme.ok.opacity(0.15) : .clear,
                           hoverBackground: Theme.key.opacity(0.1), cornerRadius: 9) {
            HStack(spacing: 11) {
                SymbolIcon(name: page.symbol, size: 16, weight: .medium)
                Text(page.rawValue).font(.system(size: 14, weight: selected ? .semibold : .regular))
                Spacer()
            }
            .foregroundStyle(selected ? Theme.key : Theme.front)
            .padding(.horizontal, 11)
            .frame(height: 40)
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var header: some View {
        HStack(spacing: 14) {
            Text(session.page.rawValue).font(.system(size: 20, weight: .semibold))
            Spacer()
            if session.page == .layout {
                Button(action: editor.undo) {
                    Label("撤销", systemImage: "arrow.uturn.backward").labelStyle(.iconOnly)
                }
                .buttonStyle(.plain)
                .disabled(!editor.canUndo)
                .help("撤销上一步 (⌘Z)")
                Divider().frame(height: 15)
            }
            if session.page == .dashboard {
                ResourceTimestamp(state: editor.state)
                Divider().frame(height: 15)
                SettingsLink("监控设置") { session.navigate(.monitor) }
            } else if session.page != .about {
                Button("恢复默认", action: reset).buttonStyle(.plain).help("恢复本页默认设置")
            }
            if session.page == .layout {
                Menu("布局预设") {
                    ForEach(Config.presets) { preset in
                        let selected = editor.config.order == preset.config.order && ModuleID.allCases.allSatisfy {
                            editor.config[$0] == preset.config[$0]
                        }
                        Button { editor.select(preset) } label: {
                            if selected { Label(preset.title, systemImage: "checkmark") }
                            else { Text(preset.title) }
                        }
                    }
                }.fixedSize()
            }
        }.padding(.top, 10)
    }

    @ViewBuilder private var content: some View {
        switch session.page {
        case .dashboard: ResourceDetail(state: editor.state, metric: session.metric)
        case .general: GeneralSettingsView(preferences: preferences, login: session.login, navigate: session.navigate)
        case .layout: LayoutView(editor: editor)
        case .monitor: MonitorSettingsView(preferences: preferences, navigate: session.navigate)
        case .capture: CaptureSettingsView(preferences: preferences, navigate: session.navigate)
        case .pin: PinSettingsView(preferences: preferences, state: editor.state, navigate: session.navigate)
        case .shortcuts: ShortcutSettingsView(state: editor.state, hotKeys: hotKeys)
        case .about: AboutSettingsView()
        }
    }

    private func reset() {
        switch session.page {
        case .general:
            preferences.general = GeneralPreferences()
            session.login.setEnabled(false)
        case .layout: editor.reset()
        case .monitor: preferences.monitor = MonitorPreferences()
        case .capture: preferences.capture = CapturePreferences()
        case .pin: preferences.pin = PinPreferences()
        case .shortcuts: hotKeys.resetShortcuts()
        case .dashboard, .about: break
        }
    }
}
