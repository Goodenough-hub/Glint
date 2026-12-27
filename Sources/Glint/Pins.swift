import AppKit
import GlintCore

/// 贴图与设置预览共用的外轮廓。只在内容以外绘制，半透明时也不会给图片染色。
final class PinOutlineView: NSView {
    static let padding: CGFloat = 60
    static let radius: CGFloat = 11
    var showBorder = true { didSet { if oldValue != showBorder { needsDisplay = true } } }
    var showShadow = true { didSet { if oldValue != showShadow { needsDisplay = true } } }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let rect = bounds.insetBy(dx: Self.padding, dy: Self.padding)
        guard !rect.isEmpty else { return }
        let shape = CGPath(roundedRect: rect, cornerWidth: Self.radius, cornerHeight: Self.radius, transform: nil)
        context.saveGState()
        defer { context.restoreGState() }
        context.addRect(bounds)
        context.addPath(shape)
        context.clip(using: .evenOdd)
        if showShadow {
            func shadow(_ color: UInt32, alpha: CGFloat, blur: CGFloat, x: CGFloat = 0, y: CGFloat = 0) {
                context.setShadow(offset: CGSize(width: x, height: y), blur: blur,
                                  color: NSColor(hex: color, alpha: alpha).cgColor)
                context.addPath(shape)
                context.fillPath()
            }
            shadow(0x10274B, alpha: 0.29, blur: 32, x: 3, y: -12)
            shadow(0x7664FF, alpha: 0.55, blur: 23, x: 4, y: -5)
            shadow(0x629CFF, alpha: 0.85, blur: 14)
            shadow(0xA6D9FF, alpha: 1, blur: 4)
            context.setShadow(offset: .zero, blur: 0, color: nil)
        }
        if showBorder {
            context.setStrokeColor(NSColor(hex: 0xDEEDFF, alpha: 0.81).cgColor)
            context.setLineWidth(2) // 内侧已裁掉，外沿保留 1 pt。
            context.addPath(shape)
            context.strokePath()
        }
    }
}

final class PinPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    var presentation = PinPresentation()
    private let outline = PinOutlineView()
    private var decoration: NSPanel?

    // 只有内容窗口接收鼠标。下层子窗口随父窗口拖动，不占用光晕覆盖的点击区域。
    private func syncDecoration() {
        guard isVisible, outline.showBorder || outline.showShadow else {
            if let decoration {
                removeChildWindow(decoration)
                decoration.orderOut(nil)
                self.decoration = nil
            }
            return
        }
        let rect = frame.insetBy(dx: -PinOutlineView.padding, dy: -PinOutlineView.padding)
        if let decoration {
            decoration.alphaValue = alphaValue
            if decoration.frame != rect { decoration.setFrame(rect, display: true) }
            return
        }
        let backdrop = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel],
                               backing: .buffered, defer: false)
        backdrop.isOpaque = false
        backdrop.backgroundColor = .clear
        backdrop.ignoresMouseEvents = true
        backdrop.hasShadow = false
        backdrop.hidesOnDeactivate = false
        backdrop.isReleasedWhenClosed = false
        backdrop.collectionBehavior = collectionBehavior
        backdrop.level = level
        backdrop.alphaValue = alphaValue
        backdrop.contentView = outline
        backdrop.setFrame(rect, display: false)
        addChildWindow(backdrop, ordered: .below)
        decoration = backdrop
    }

    func show() {
        orderFrontRegardless()
        (contentView as? PinContentView)?.updateHover()
        syncDecoration()
    }

    func hide() {
        orderOut(nil)
        syncDecoration()
    }

    func apply(_ preferences: PinPreferences, resize: Bool) {
        guard let content = contentView as? PinContentView else { return }
        alphaValue = presentation.opacity(for: preferences)
        outline.showBorder = preferences.showBorder
        outline.showShadow = preferences.showShadow
        if resize {
            let screenSize = (screen ?? NSScreen.main)?.visibleFrame.size
            let size = presentation.size(for: preferences, original: content.image.size, screen: screenSize)
            let origin = NSPoint(x: frame.minX, y: frame.maxY - size.height)
            setFrame(NSRect(origin: origin, size: size), display: true)
        }
        syncDecoration()
    }

    func zoom(by factor: CGFloat, around anchor: CGPoint) {
        guard let content = contentView as? PinContentView,
              let visible = (screen ?? NSScreen.main)?.visibleFrame else { return }
        let rect = PinPresentation.zoomedFrame(frame, by: factor, around: anchor,
                                               originalWidth: content.image.size.width, visibleFrame: visible)
        guard rect != frame else { return }
        presentation.setManualSize(rect.size)
        setFrame(rect, display: true)
        syncDecoration()
    }
}

final class PinContentView: NSView {
    let image: NSImage
    var onClose: (() -> Void)?
    var onZoom: ((CGFloat, CGPoint) -> Void)?
    var onDoubleClick: (() -> Void)?
    private let closeButton = NSButton(frame: .zero)

    init(image: NSImage) {
        self.image = image
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = PinOutlineView.radius
        layer?.masksToBounds = true
        layer?.backgroundColor = NSColor.black.cgColor
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .inVisibleRect, .mouseEnteredAndExited],
                                       owner: self, userInfo: nil))

        closeButton.isBordered = false
        closeButton.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "关闭贴图")?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 10, weight: .bold))
        closeButton.imageScaling = .scaleProportionallyUpOrDown
        closeButton.contentTintColor = .white
        closeButton.toolTip = "关闭贴图"
        closeButton.target = self
        closeButton.action = #selector(closeClicked)
        closeButton.wantsLayer = true
        closeButton.isHidden = true
        closeButton.layer?.backgroundColor = NSColor(hex: 0x142B3C).cgColor
        closeButton.layer?.borderColor = NSColor.white.cgColor
        closeButton.layer?.borderWidth = 1
        closeButton.autoresizingMask = [.minXMargin, .minYMargin]
        addSubview(closeButton)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isOpaque: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func updateHover() {
        guard let window else { return }
        closeButton.isHidden = !bounds.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil))
    }

    override func mouseEntered(with event: NSEvent) { closeButton.isHidden = false }
    override func mouseExited(with event: NSEvent) { closeButton.isHidden = true }

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: .openHand)
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount.isMultiple(of: 2) {
            onDoubleClick?()
        } else {
            NSCursor.closedHand.push()
            defer { NSCursor.pop() }
            window?.performDrag(with: event)
        }
    }

    override func layout() {
        super.layout()
        let side = min(23, bounds.width, bounds.height)
        let inset = min(5, (min(bounds.width, bounds.height) - side) / 2)
        closeButton.frame = NSRect(x: bounds.width - side - inset, y: bounds.height - side - inset,
                                   width: side, height: side)
        closeButton.layer?.cornerRadius = side / 2
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        image.draw(
            in: bounds,
            from: .zero,
            operation: .sourceOver,
            fraction: 1,
            respectFlipped: true,
            hints: [.interpolation: NSImageInterpolation.high]
        )
    }

    override func scrollWheel(with event: NSEvent) {
        let delta = event.scrollingDeltaY
        guard abs(delta) > 0.01, let window else { return }
        onZoom?(delta > 0 ? 1.1 : 0.9, window.convertPoint(toScreen: event.locationInWindow))
    }

    override func magnify(with event: NSEvent) {
        guard let window else { return }
        onZoom?(1 + event.magnification, window.convertPoint(toScreen: event.locationInWindow))
    }

    @objc private func closeClicked() {
        onClose?()
    }
}

final class PinManager: NSObject, NSWindowDelegate {
    var count: Int { entries.count }
    static let budgetBytes = 24 * 1024 * 1024

    var onPinsChanged: (([PinInfo]) -> Void)?
    var onNote: ((String) -> Void)?
    var preferences = PinPreferences() {
        didSet {
            guard oldValue != preferences else { return }
            for entry in entries {
                let panel = entry.panel
                let resize = oldValue.scale != preferences.scale || panel.presentation.activeAction == .originalSize
                panel.presentation.update(from: oldValue, to: preferences)
                panel.apply(preferences, resize: resize)
            }
        }
    }

    private struct Entry {
        let info: PinInfo
        let panel: PinPanel
    }

    private var entries: [Entry] = []
    private var nextIndex = 1
    private var cascadeIndex = 0

    /// frame 是 AppKit 全局坐标下的图片内容区域，不含描边或光晕。
    @discardableResult
    func pin(_ cgImage: CGImage, source: String = "贴图", at frame: CGRect? = nil) -> PinInfo? {
        guard count < CapturePreferences.maxPins else {
            onNote?("最多同时保留 \(CapturePreferences.maxPins) 张贴图，请先关闭一张")
            return nil
        }
        let pixelW = cgImage.width
        let pixelH = cgImage.height
        guard pixelW > 0, pixelH > 0 else {
            onNote?("图像尺寸无效，无法贴图")
            return nil
        }

        if let frame, frame.isEmpty || !frame.origin.x.isFinite || !frame.origin.y.isFinite ||
            !frame.size.width.isFinite || !frame.size.height.isFinite {
            onNote?("贴图区域无效")
            return nil
        }
        let screen = NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let scale = screen?.backingScaleFactor ?? 2
        let original = frame?.size ?? NSSize(width: max(1, CGFloat(pixelW) / scale),
                                             height: max(1, CGFloat(pixelH) / scale))
        var presentation = PinPresentation()
        let rect = presentation.initialFrame(at: frame, preferences: preferences, original: original,
                                             visibleFrame: visible, cascadeIndex: cascadeIndex)
        if frame == nil { cascadeIndex += 1 }

        let panel = PinPanel(
            contentRect: rect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.presentation = presentation
        panel.hasShadow = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.becomesKeyOnlyIfNeeded = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.delegate = self

        let nsImage = NSImage(cgImage: cgImage, size: original)
        let content = PinContentView(image: nsImage)
        content.frame = NSRect(origin: .zero, size: rect.size)
        content.autoresizingMask = [.width, .height]

        let index = nextIndex
        nextIndex += 1
        let title = "\(source) #\(index)"
        let bytes = cgImage.bytesPerRow > 0 ? cgImage.bytesPerRow * cgImage.height : pixelW * pixelH * 4
        let info = PinInfo(id: UUID(), title: title, width: pixelW, height: pixelH, bytes: bytes)

        content.onClose = { [weak self] in self?.close(id: info.id) }
        content.onZoom = { [weak panel] factor, anchor in panel?.zoom(by: factor, around: anchor) }
        content.onDoubleClick = { [weak self, weak panel] in
            guard let self, let panel else { return }
            panel.presentation.doubleClick(self.preferences.doubleClick)
            switch panel.presentation.activeAction {
            case .close:
                self.close(id: info.id)
            case .hide:
                panel.hide()
                self.onNote?("已隐藏\(title) · 从菜单栏「隐藏 / 显示贴图」恢复")
            case .originalSize, .halfOpacity, nil:
                panel.apply(self.preferences, resize: self.preferences.doubleClick == .originalSize)
            }
        }
        panel.contentView = content
        panel.apply(preferences, resize: false)

        panel.setFrame(rect, display: false)
        panel.show()

        entries.append(Entry(info: info, panel: panel))
        onPinsChanged?(entries.map(\.info))
        onNote?("已生成\(title) · 滚轮缩放 · 拖动移动")
        return info
    }

    func close(id: UUID) {
        guard let index = entries.firstIndex(where: { $0.info.id == id }) else { return }
        let entry = entries.remove(at: index)
        entry.panel.hide()
        entry.panel.delegate = nil
        onPinsChanged?(entries.map(\.info))
        onNote?("已关闭\(entry.info.title)")
    }

    func closeAll() {
        guard !entries.isEmpty else {
            onNote?("没有可关闭的贴图")
            return
        }
        let count = entries.count
        for entry in entries {
            entry.panel.hide()
            entry.panel.delegate = nil
        }
        entries.removeAll()
        onPinsChanged?([])
        onNote?("已关闭全部 \(count) 张贴图")
    }

    func toggleVisibility() {
        guard !entries.isEmpty else {
            onNote?("没有贴图可显示")
            return
        }
        // 双击可以单独隐藏某张贴图；有隐藏项时，第一次点击菜单就恢复全部。
        let hidden = entries.allSatisfy { $0.panel.isVisible }
        for entry in entries {
            if hidden {
                entry.panel.hide()
            } else {
                if entry.panel.presentation.activeAction == .hide {
                    entry.panel.presentation.doubleClick(.hide)
                }
                entry.panel.show()
            }
        }
        onNote?(hidden ? "已隐藏 \(entries.count) 张贴图" : "已显示 \(entries.count) 张贴图")
    }

    func shutdown() {
        for entry in entries {
            entry.panel.hide()
            entry.panel.delegate = nil
        }
        entries.removeAll()
    }
}
