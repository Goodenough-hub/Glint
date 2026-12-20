import AppKit
import SwiftUI
import BarLensCore

final class SettingsPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class MenuActionItem: NSMenuItem {
    private let handler: () -> Void

    init(
        title: String,
        keyEquivalent: String = "",
        modifiers: NSEvent.ModifierFlags = [.command],
        enabled: Bool = true,
        handler: @escaping () -> Void
    ) {
        self.handler = handler
        super.init(title: title, action: nil, keyEquivalent: keyEquivalent)
        if !keyEquivalent.isEmpty {
            keyEquivalentModifierMask = modifiers
        }
        isEnabled = enabled
        target = self
        action = #selector(fire)
    }

    required init(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc private func fire() {
        handler()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let state = AppState()
    private let monitor = SystemMonitor()
    private let statusBar = StatusBarController()
    private let hotKeys = HotKeyCenter()
    private let panelController: PanelController
    private let pinManager = PinManager()
    private let captureController: CaptureController

    private var settingsWindow: SettingsPanel?
    private var settingsHosting: NSHostingView<SettingsView>?
    private var contextMenuAnchorButton: NSStatusBarButton?
    private var wakeObserver: NSObjectProtocol?
    private var sleepObserver: NSObjectProtocol?
    private var powerObserver: NSObjectProtocol?

    override init() {
        let panel = PanelController(state: state)
        self.panelController = panel
        self.captureController = CaptureController(state: state, pinManager: pinManager)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        wireActions()
        wireMonitor()
        wireStatusBar()
        wirePanel()
        wireHotKeys()

        state.onConfigChange = { [weak self] _ in
            self?.refreshStatusBar()
        }

        pinManager.onPinsChanged = { [weak self] pins in
            self?.state.updatePins(pins)
        }
        pinManager.onNote = { [weak self] text in
            self?.state.postNote(text)
        }

        observeSystemNotifications()
        monitor.start()
        refreshStatusBar()

        if state.config.menuEntries.isEmpty {
            showSettings()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        hotKeys.unregister()
        monitor.stop()
        pinManager.shutdown()
        captureController.cancelActiveCapture()
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        if let sleepObserver { NSWorkspace.shared.notificationCenter.removeObserver(sleepObserver) }
        if let powerObserver { NotificationCenter.default.removeObserver(powerObserver) }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            showSettings()
        }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    // MARK: - Wiring

    private func wireActions() {
        state.actions = PaletteActions(
            captureRegion: { [weak self] in
                self?.panelController.close()
                self?.captureController.captureRegion()
            },
            captureWindow: { [weak self] in
                self?.panelController.close()
                self?.captureController.captureWindow()
            },
            captureScreen: { [weak self] in
                self?.panelController.close()
                self?.captureController.captureScreen()
            },
            pinFromClipboard: { [weak self] in
                self?.captureController.pinFromClipboard()
            },
            openSettings: { [weak self] in
                self?.showSettings()
            },
            closePanel: { [weak self] in
                self?.panelController.close()
            },
            togglePinPanel: { [weak self] in
                self?.pinManager.toggleVisibility()
            },
            closeAllPins: { [weak self] in
                self?.pinManager.closeAll()
            },
            closePin: { [weak self] id in
                self?.pinManager.close(id: id)
            },
            refreshNow: { [weak self] in
                self?.monitor.refreshNow()
            }
        )
    }

    private func wireMonitor() {
        monitor.onSnapshot = { [weak self] snapshot in
            guard let self else { return }
            self.state.applySnapshot(snapshot)
            self.refreshStatusBar()
        }
        monitor.onProcesses = { [weak self] samples in
            self?.state.updateProcesses(samples)
        }
    }

    private func wireStatusBar() {
        statusBar.onClick = { [weak self] entry, button in
            self?.togglePanel(entry: entry, button: button)
        }
        statusBar.onRightClick = { [weak self] _, button in
            self?.showContextMenu(button: button)
        }
    }

    private func wirePanel() {
        panelController.onVisibilityChange = { [weak self] entryID in
            guard let self else { return }
            self.monitor.setForeground(entryID != nil)
            self.refreshStatusBar()
        }
    }

    private func wireHotKeys() {
        hotKeys.onAction = { [weak self] action in
            guard let self else { return }
            switch action {
            case .region:
                self.panelController.close()
                self.captureController.captureRegion()
            case .screen:
                self.panelController.close()
                self.captureController.captureScreen()
            case .pinClipboard:
                self.captureController.pinFromClipboard()
            }
        }
        hotKeys.registerDefaults()
        if !hotKeys.registrationErrors.isEmpty {
            let descriptions = hotKeys.registrationErrors
                .sorted { $0.key.rawValue < $1.key.rawValue }
                .map { "\(hotKeyName($0.key))（状态 \($0.value)）" }
            state.hotkeyError = descriptions.joined(separator: "、") + " 被其他应用占用"
        }
    }

    private func hotKeyName(_ action: HotKeyCenter.Action) -> String {
        switch action {
        case .region: return "区域截图 ⌥⇧S"
        case .screen: return "当前屏截图 ⌥⇧F"
        case .pinClipboard: return "剪贴板贴图 ⌘⇧V"
        }
    }

    private func observeSystemNotifications() {
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        sleepObserver = workspaceCenter.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.monitor.resetBaseline()
        }
        wakeObserver = workspaceCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.monitor.resetBaseline()
            self?.monitor.setForeground(self?.panelController.isVisible == true)
            self?.monitor.refreshNow()
        }
        powerObserver = NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            self.monitor.resetBaseline()
            self.monitor.refreshNow()
        }
    }

    // MARK: - Status bar & panel

    private func refreshStatusBar() {
        statusBar.update(
            entries: state.config.menuEntries,
            snapshot: state.snapshot,
            history: state.history,
            config: state.config,
            expandedID: panelController.isVisible ? panelController.visibleEntryID : nil
        )
        let width = Int(ceil(statusBar.totalWidth))
        if state.barWidth != width {
            state.barWidth = width
        }
    }

    private func togglePanel(entry: MenuEntry, button: NSStatusBarButton) {
        if panelController.isVisible, panelController.visibleEntryID == entry.id {
            panelController.close()
            return
        }
        if panelController.lastAutoClosedEntryID == entry.id,
           Date().timeIntervalSince(panelController.lastAutoClosedAt) < 0.35 {
            return
        }
        panelController.show(entry: entry, anchor: button)
    }

    private func openOverview(anchorButton: NSStatusBarButton?) {
        let entries = state.config.menuEntries
        let anchor = entries.first(where: { $0.id == "home" }) ?? entries.first
        let homeEntry = MenuEntry(kind: .combined, modules: ModuleID.allCases)
        let button = anchor.flatMap { anchorButton ?? statusBar.button(for: $0.id) }
        panelController.show(entry: homeEntry, anchor: button)
    }

    // MARK: - Context menu

    private func showContextMenu(button: NSStatusBarButton) {
        contextMenuAnchorButton = button
        let menu = NSMenu()
        menu.autoenablesItems = false

        menu.addItem(MenuActionItem(title: "区域截图", keyEquivalent: "s", modifiers: [.option, .shift]) { [weak self] in
            self?.panelController.close()
            self?.captureController.captureRegion()
        })
        menu.addItem(MenuActionItem(title: "窗口截图") { [weak self] in
            self?.panelController.close()
            self?.captureController.captureWindow()
        })
        menu.addItem(MenuActionItem(title: "当前屏截图", keyEquivalent: "f", modifiers: [.option, .shift]) { [weak self] in
            self?.panelController.close()
            self?.captureController.captureScreen()
        })
        menu.addItem(.separator())
        menu.addItem(MenuActionItem(title: "从剪贴板贴图", keyEquivalent: "v", modifiers: [.command, .shift]) { [weak self] in
            self?.captureController.pinFromClipboard()
        })
        let hasPins = !state.pins.isEmpty
        menu.addItem(MenuActionItem(title: "隐藏 / 显示贴图", enabled: hasPins) { [weak self] in
            self?.pinManager.toggleVisibility()
        })
        menu.addItem(MenuActionItem(title: "关闭全部贴图", enabled: hasPins) { [weak self] in
            self?.pinManager.closeAll()
        })
        menu.addItem(.separator())
        menu.addItem(MenuActionItem(title: "系统概览") { [weak self] in
            guard let self else { return }
            self.panelController.close()
            self.openOverview(anchorButton: self.contextMenuAnchorButton)
        })
        menu.addItem(MenuActionItem(title: "菜单栏设置…", keyEquivalent: ",") { [weak self] in
            self?.showSettings()
        })
        menu.addItem(.separator())
        menu.addItem(MenuActionItem(title: "退出 BarLens", keyEquivalent: "q") {
            NSApp.terminate(nil)
        })

        let location = NSPoint(x: 0, y: button.bounds.height + 2)
        menu.popUp(positioning: nil, at: location, in: button)
    }

    // MARK: - Settings window

    private func showSettings() {
        if settingsWindow == nil {
            buildSettingsWindow()
        }
        guard let window = settingsWindow else { return }
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func buildSettingsWindow() {
        let view = SettingsView(
            state: state,
            onOpenOverview: { [weak self] in
                guard let self else { return }
                self.closeSettings()
                self.openOverview(anchorButton: nil)
            },
            onQuit: {
                NSApp.terminate(nil)
            },
            onClose: { [weak self] in
                self?.closeSettings()
            }
        )
        let hosting = NSHostingView(rootView: view)
        hosting.sizingOptions = [.intrinsicContentSize]
        hosting.layoutSubtreeIfNeeded()
        let fitting = hosting.fittingSize
        let width: CGFloat = 426
        let height = max(200, ceil(fitting.height))
        let window = SettingsPanel(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.isMovableByWindowBackground = false
        window.contentView = hosting
        window.setContentSize(NSSize(width: width, height: height))
        settingsHosting = hosting
        settingsWindow = window
    }

    private func closeSettings() {
        settingsWindow?.orderOut(nil)
    }
}
