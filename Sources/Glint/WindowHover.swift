import AppKit
import GlintCore

final class WindowHover {
    private var panels: [CaptureOverlayWindow] = []
    private var keyMonitor: Any?
    private var refreshTask: Task<Void, Never>?
    private var targets: WindowHitMap?

    func show(
        onSelect: @escaping (CGWindowID) -> Void,
        onRegion: @escaping () -> Void,
        onCancel: @escaping () -> Void
    ) {
        dismiss()
        let screens = NSScreen.screens
        guard let primaryScreenTop = screens.first?.frame.maxY else {
            onCancel()
            return
        }

        for screen in screens {
            let panel = CaptureOverlayWindow(frame: screen.frame)
            let view = WindowHoverView(frame: CGRect(origin: .zero, size: screen.frame.size))
            view.onMove = { [weak self] point in self?.highlight(at: point) }
            view.onClick = { [weak self] point in
                if let window = self?.targets?.hit(at: point) { onSelect(window.id) }
            }
            view.onRightClick = onCancel
            panel.contentView = view
            panel.setFrame(screen.frame, display: false)
            panels.append(panel)
            panel.orderFrontRegardless()
        }
        let mouse = NSEvent.mouseLocation
        let active = panels.first { NSMouseInRect(mouse, $0.frame, false) } ?? panels.first
        active?.makeKeyAndOrderFront(nil)
        NSCursor.crosshair.push()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            switch event.keyCode {
            case 53: onCancel()
            case 49: if !event.isARepeat { onRegion() }
            default: return event
            }
            return nil
        }
        highlight(at: mouse)

        // 只在点选期间刷新层叠顺序，鼠标移动时直接命中内存中的列表。
        refreshTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                let map = await Self.readWindows(primaryScreenTop: primaryScreenTop)
                guard !Task.isCancelled else { return }
                self?.targets = map
                self?.highlight(at: NSEvent.mouseLocation)
                try? await Task.sleep(for: .milliseconds(400))
            }
        }
    }

    private static func readWindows(primaryScreenTop: CGFloat) async -> WindowHitMap {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
        return WindowHitMap(windows: windows, excludingPID: getpid(), primaryScreenTop: primaryScreenTop)
    }

    private func highlight(at point: CGPoint) {
        let window = targets?.hit(at: point)
        let hint: String
        if let targets {
            hint = targets.isEmpty ? "没有可选窗口" : (window == nil ? "移到窗口上" : "单击截取窗口")
        } else {
            hint = "正在读取窗口…"
        }
        for panel in panels {
            guard let view = panel.contentView as? WindowHoverView else { continue }
            let frame = window.map { panel.convertFromScreen($0.frame) } ?? .null
            view.update(frame: frame.intersects(view.bounds) ? frame : .null,
                        hint: NSMouseInRect(point, panel.frame, false) ? hint : nil)
        }
    }

    func dismiss() {
        refreshTask?.cancel()
        refreshTask = nil
        targets = nil
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        if !panels.isEmpty { NSCursor.pop() }
        for panel in panels {
            panel.orderOut(nil)
            panel.contentView = nil
            panel.close()
        }
        panels.removeAll()
    }

    deinit { dismiss() }
}

private final class WindowHoverView: NSView {
    var onMove: ((CGPoint) -> Void)?
    var onClick: ((CGPoint) -> Void)?
    var onRightClick: (() -> Void)?
    private var highlight = CGRect.null
    private var hint: String?

    override init(frame: NSRect) {
        super.init(frame: frame)
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.activeAlways, .inVisibleRect, .mouseMoved, .mouseEnteredAndExited],
            owner: self, userInfo: nil
        ))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }

    override func mouseMoved(with event: NSEvent) {
        if let window { onMove?(window.convertPoint(toScreen: event.locationInWindow)) }
    }

    override func mouseDown(with event: NSEvent) {
        if let window { onClick?(window.convertPoint(toScreen: event.locationInWindow)) }
    }

    override func rightMouseDown(with event: NSEvent) { onRightClick?() }

    func update(frame: CGRect, hint: String?) {
        guard highlight != frame || self.hint != hint else { return }
        highlight = frame
        self.hint = hint
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let shade = NSBezierPath(rect: bounds)
        shade.windingRule = .evenOdd
        if !highlight.isNull { shade.appendRect(highlight) }
        NSColor.black.withAlphaComponent(0.32).setFill()
        shade.fill()
        if !highlight.isNull {
            let target = NSBezierPath(rect: highlight.insetBy(dx: 1, dy: 1))
            Theme.nsKey.withAlphaComponent(0.16).setFill()
            target.fill()
            Theme.nsKey.setStroke()
            target.lineWidth = 2
            target.stroke()
        }
        guard let hint else { return }
        let text = NSAttributedString(string: "\(hint)    空格  切换区域    Esc / 右键  取消", attributes: [
            .font: NSFont.systemFont(ofSize: 13, weight: .medium),
            .foregroundColor: Theme.nsFront,
        ])
        let size = text.size()
        let origin = CGPoint(x: (bounds.midX - size.width / 2).rounded(), y: 72)
        let box = CGRect(origin: origin, size: size).insetBy(dx: -16, dy: -9)
        NSColor.windowBackgroundColor.withAlphaComponent(0.96).setFill()
        NSBezierPath(roundedRect: box, xRadius: 10, yRadius: 10).fill()
        text.draw(at: origin)
    }
}
