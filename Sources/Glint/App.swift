import AppKit
import SwiftUI
import GlintCore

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

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let state = AppState()
    private let monitor = SystemMonitor()
    private let statusBar = StatusBarController()
    private let hotKeys = HotKeyCenter()
    private let panelController: PanelController
    private let pinManager = PinManager()
    private let captureController: CaptureController

    private var settingsWindow: SettingsWindow?
    private weak var contextMenuAnchorButton: NSStatusBarButton?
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

        wirePreferences()
        wireActions()
        wireMonitor()
        wireStatusBar()
        wirePanel()
        wireHotKeys()

        state.onConfigChange = { [weak self] _ in
            guard let self else { return }
            if self.panelController.isVisible { self.panelController.close() }
            else { self.refreshStatusBar() }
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

        if state.preferences.general.shouldOpenSettings(layout: state.config) {
            showSettings(startPage)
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
        showSettings(settingsWindow?.page ?? startPage)
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    // MARK: - Wiring

    private func wirePreferences() {
        let preferences = state.preferences
        NSApp.appearance = preferences.general.appearance.appAppearance
        monitor.configure(preferences.monitor, lowPower: preferences.general.lowPower)
        pinManager.preferences = preferences.pin
        preferences.onGeneralChange = { [weak self] old, new in
            if old.appearance != new.appearance { NSApp.appearance = new.appearance.appAppearance }
            if let self, old.lowPower != new.lowPower {
                self.monitor.configure(self.state.preferences.monitor, lowPower: new.lowPower)
            }
        }
        preferences.onMonitorChange = { [weak self] settings in
            guard let self else { return }
            self.monitor.configure(settings, lowPower: self.state.preferences.general.lowPower)
            self.refreshStatusBar()
        }
        preferences.onPinChange = { [weak self] settings in
            self?.pinManager.preferences = settings
        }
    }

    private func wireActions() {
        state.actions = PaletteActions(
            capture: { [weak self] action in
                guard let self else { return }
                if action != .pinClipboard { self.panelController.close() }
                self.captureController.perform(action)
            },
            openHotKeys: { [weak self] in
                self?.showSettings(.shortcuts)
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
            },
            scanDisk: { [weak self] in self?.monitor.scanDisk() },
            quit: {
                NSApp.terminate(nil)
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
        monitor.onDiskFiles = { [weak self] files, status in
            self?.state.updateDiskFiles(files)
            self?.state.diskScan = status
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
        panelController.onVisibilityChange = { [weak self] _ in
            guard let self else { return }
            self.updateMonitorDemand()
            self.refreshStatusBar()
        }
    }

    private func wireHotKeys() {
        hotKeys.onAction = state.actions.capture
        hotKeys.onChange = { [weak self] in
            guard let self else { return }
            self.state.shortcuts = Dictionary(uniqueKeysWithValues: CaptureAction.allCases.map {
                ($0, self.hotKeys.label(for: $0))
            })
            self.state.hotkeyError = self.hotKeys.errorMessage
        }
        hotKeys.registerDefaults()
    }

    private func observeSystemNotifications() {
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        sleepObserver = workspaceCenter.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.monitor.resetBaseline()
            self?.captureController.prepareForSleep()
        }
        wakeObserver = workspaceCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.monitor.resetBaseline()
            self?.updateMonitorDemand()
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
            expandedID: panelController.isVisible ? panelController.visibleEntryID : nil,
            monitor: state.preferences.monitor
        )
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

        for action in CaptureAction.allCases {
            if action == .pinClipboard { menu.addItem(.separator()) }
            let (key, flags) = hotKeys.menuKey(for: action)
            menu.addItem(MenuActionItem(title: action.title, keyEquivalent: key, modifiers: flags) { [weak self] in
                self?.state.actions.capture(action)
            })
        }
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
        menu.addItem(MenuActionItem(title: "截图快捷键…", handler: state.actions.openHotKeys))
        menu.addItem(MenuActionItem(title: "偏好设置…", keyEquivalent: ",") { [weak self] in
            self?.showSettings()
        })
        menu.addItem(.separator())
        menu.addItem(MenuActionItem(title: "退出 Glint", keyEquivalent: "q") {
            NSApp.terminate(nil)
        })

        let location = NSPoint(x: 0, y: button.bounds.height + 2)
        menu.popUp(positioning: nil, at: location, in: button)
    }

    // MARK: - Settings window

    private var startPage: SettingsPage {
        state.config.barModuleCount == 0 ? .layout : .dashboard
    }

    private func updateMonitorDemand() {
        monitor.setDemand(MonitorDemand(panel: panelController.isVisible, dashboard: settingsWindow?.visibleMetric))
    }

    func windowDidChangeOcclusionState(_ notification: Notification) {
        updateMonitorDemand()
    }

    func windowDidMiniaturize(_ notification: Notification) {
        updateMonitorDemand()
    }

    func windowDidDeminiaturize(_ notification: Notification) {
        updateMonitorDemand()
    }

    private func showSettings(_ page: SettingsPage = .layout) {
        if panelController.isVisible { panelController.close() }
        if settingsWindow == nil {
            let window = SettingsWindow(state: state, hotKeys: hotKeys, page: page)
            window.delegate = self
            window.onMonitorChange = { [weak self] in self?.updateMonitorDemand() }
            window.center()
            settingsWindow = window
        }
        guard let window = settingsWindow else { return }
        window.page = page
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        updateMonitorDemand()
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? SettingsWindow, window === settingsWindow else { return }
        window.contentView = nil
        settingsWindow = nil
        updateMonitorDemand()
    }
}
