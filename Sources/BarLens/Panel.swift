import AppKit
import Combine
import SwiftUI
import BarLensCore

final class PanelLayoutModel: ObservableObject {
    @Published var tailX: CGFloat = 48
    @Published var entryID: String = "home"
}

struct ArrowShape: Shape {
    var tipX: CGFloat

    func path(in rect: CGRect) -> Path {
        let x = min(max(tipX, 16), max(16, rect.width - 16))
        var path = Path()
        path.move(to: CGPoint(x: x, y: 0))
        path.addLine(to: CGPoint(x: x + 7, y: rect.maxY))
        path.addLine(to: CGPoint(x: x - 7, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

struct PanelChrome: View {
    @ObservedObject var state: AppState
    @ObservedObject var layout: PanelLayoutModel
    let onBack: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                Color.clear.frame(height: panelArrowHeight)
                ArrowShape(tipX: layout.tailX)
                    .fill(Theme.sheet)
            }
            PanelView(state: state, entryID: layout.entryID, onBack: onBack)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Theme.line.opacity(0.45), lineWidth: 0.7)
                )
        }
        .frame(width: panelWidth)
    }
}

private let panelWidth: CGFloat = 352
private let panelArrowHeight: CGFloat = 7

final class PalettePanel: NSPanel {
    var onEscape: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }
}

final class PanelController: NSObject, NSWindowDelegate {
    let state: AppState
    var onVisibilityChange: ((String?) -> Void)?
    private(set) var visibleEntryID: String?
    private(set) var lastAutoClosedEntryID: String?
    private(set) var lastAutoClosedAt = Date.distantPast
    var isVisible: Bool { panel?.isVisible == true }

    private let layout = PanelLayoutModel()
    private var panel: PalettePanel?
    private var hosting: NSHostingView<PanelChrome>?
    private var resizeCancellable: AnyCancellable?
    private var keyMonitor: Any?
    private weak var anchorButton: NSStatusBarButton?

    init(state: AppState) {
        self.state = state
        super.init()
    }

    func show(entry: MenuEntry, anchor: NSStatusBarButton?) {
        anchorButton = anchor
        visibleEntryID = entry.id
        layout.entryID = entry.id
        state.page = entry.page
        state.pinned = false

        ensurePanel()
        guard let panel, let hosting else { return }
        hosting.rootView = PanelChrome(state: state, layout: layout) { [weak self] in
            self?.state.page = .home
        }
        panel.makeKeyAndOrderFront(nil)
        installKeyMonitor()
        resize()
        subscribeResize()
        onVisibilityChange?(entry.id)
    }

    func close(autoClosedEntryID: String? = nil) {
        guard let panel else { return }
        if panel.isVisible {
            if let autoClosedEntryID {
                lastAutoClosedEntryID = autoClosedEntryID
                lastAutoClosedAt = Date()
            }
            panel.orderOut(nil)
        }
        visibleEntryID = nil
        state.pinned = false
        removeKeyMonitor()
        resizeCancellable = nil
        onVisibilityChange?(nil)
    }

    func closeIfNotPinned() {
        guard isVisible, !state.pinned else { return }
        close()
    }

    private func ensurePanel() {
        guard panel == nil else { return }
        let panel = PalettePanel(
            contentRect: NSRect(x: 0, y: 0, width: panelWidth, height: 420),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .utilityWindow
        panel.delegate = self
        panel.onEscape = { [weak self] in self?.close() }

        let hosting = NSHostingView(rootView: PanelChrome(state: state, layout: layout) { [weak self] in
            self?.state.page = .home
        })
        hosting.sizingOptions = [.intrinsicContentSize]
        panel.contentView = hosting
        self.hosting = hosting
        self.panel = panel
    }

    private func resize() {
        guard let panel, let hosting else { return }
        hosting.layoutSubtreeIfNeeded()
        let fitting = hosting.fittingSize
        let height = max(120, ceil(fitting.height))
        let size = CGSize(width: panelWidth, height: height)

        let screen = anchorButton?.window?.screen ?? NSScreen.main
        let visible = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let anchorFrame = anchorButton.map(anchorRect(for:))
            ?? CGRect(x: visible.maxX - 60, y: visible.maxY, width: 40, height: 24)
        let placement = CaptureGeometry.panelPlacement(
            panelSize: size,
            anchor: anchorFrame,
            visibleFrame: visible,
            gap: 4,
            margin: 8
        )
        layout.tailX = placement.tailX
        panel.setFrame(placement.frame, display: true)
    }

    private func anchorRect(for button: NSStatusBarButton) -> CGRect {
        guard let window = button.window else {
            let frame = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
            return CGRect(x: frame.midX - 20, y: frame.maxY - 24, width: 40, height: 24)
        }
        let local = button.convert(button.bounds, to: nil)
        return window.convertToScreen(local)
    }

    private func subscribeResize() {
        resizeCancellable = state.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, self.isVisible else { return }
                self.resize()
            }
        }
    }

    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.isVisible else { return event }
            if event.keyCode == 53 {
                self.close()
                return nil
            }
            return event
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }

    func windowDidResignKey(_ notification: Notification) {
        guard let panel, notification.object as? NSWindow === panel else { return }
        guard !state.pinned else { return }
        let entryID = visibleEntryID
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isVisible, self.visibleEntryID == entryID else { return }
            self.close(autoClosedEntryID: entryID)
        }
    }
}
