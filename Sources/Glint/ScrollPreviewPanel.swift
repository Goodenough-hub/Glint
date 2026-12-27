import AppKit
import GlintCore

/// 蓝框完全穿透，只有独立的预览面板接收鼠标。两个窗口均不接管键盘焦点。
final class ScrollPreviewPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    private let border: CaptureOverlayWindow
    private let viewport: CGSize
    private let thumbnail = NSImageView()
    private let marker = NSView()
    private let dimensions = NSTextField(labelWithString: "")
    private let status = NSTextField(labelWithString: "正在准备…")
    private var upward = false
    private let finish = NSButton(title: "完成", target: nil, action: nil)
    private let cancel = NSButton(title: "取消", target: nil, action: nil)
    private let onFinish: () -> Void
    private let onCancel: () -> Void

    init(selection: CGRect, screen: NSScreen, pixelSize: CGSize,
         onFinish: @escaping () -> Void, onCancel: @escaping () -> Void) {
        self.onFinish = onFinish
        self.onCancel = onCancel
        viewport = pixelSize
        border = CaptureOverlayWindow(frame: selection)
        border.configureBorder(width: 2, radius: 4)
        let frame = CaptureGeometry.scrollPreviewFrame(for: selection, in: screen.visibleFrame)
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        isMovableByWindowBackground = true
        hidesOnDeactivate = false
        animationBehavior = .none
        level = .screenSaver
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let surface = NSVisualEffectView(frame: CGRect(origin: .zero, size: frame.size))
        surface.material = .hudWindow
        surface.state = .active
        surface.wantsLayer = true
        surface.layer?.cornerRadius = 12
        surface.layer?.masksToBounds = true
        contentView = surface
        let compact = frame.width > frame.height
        let controlsWidth = compact ? 140 : frame.width - 20
        let controlsX = frame.width - controlsWidth - 10
        if compact {
            thumbnail.frame = CGRect(x: 10, y: 10, width: controlsX - 22, height: frame.height - 20)
        } else {
            let title = NSTextField(labelWithString: "长图预览")
            title.font = .systemFont(ofSize: 12, weight: .semibold)
            title.frame = CGRect(x: 10, y: frame.height - 27, width: 54, height: 18)
            dimensions.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
            dimensions.textColor = .secondaryLabelColor
            dimensions.alignment = .right
            dimensions.frame = CGRect(x: 64, y: frame.height - 27, width: frame.width - 74, height: 18)
            surface.addSubview(title)
            surface.addSubview(dimensions)
            thumbnail.frame = CGRect(x: 12, y: 70, width: frame.width - 28, height: frame.height - 105)
        }
        thumbnail.imageScaling = .scaleProportionallyUpOrDown
        thumbnail.setAccessibilityLabel("长图预览")
        marker.wantsLayer = true
        marker.layer?.cornerRadius = 1.5
        status.font = .systemFont(ofSize: 12, weight: .medium)
        status.alignment = .center
        status.frame = CGRect(x: controlsX, y: compact ? 54 : 43, width: controlsWidth, height: 18)
        let buttonWidth = (controlsWidth - 6) / 2
        cancel.frame = CGRect(x: controlsX, y: compact ? 14 : 8, width: buttonWidth, height: 30)
        finish.frame = cancel.frame.offsetBy(dx: buttonWidth + 6, dy: 0)
        finish.bezelColor = .controlAccentColor
        finish.isEnabled = false
        finish.target = self
        finish.action = #selector(stopCapture)
        cancel.target = self
        cancel.action = #selector(cancelCapture)
        for view in [thumbnail, marker, status, cancel, finish] { surface.addSubview(view) }
        border.orderFrontRegardless()
        orderFrontRegardless()
    }

    func update(_ update: ScrollStitcher.Update, preview: CGImage?) {
        switch update {
        case .started:
            show(preview, height: viewport.height)
        case .appended(let height), .prepended(let height):
            if case .prepended = update { upward = true }
            finish.isEnabled = true
            show(preview, height: CGFloat(height))
        case .unchanged, .unmatched:
            break
        case .limitReached:
            finishing()
            return
        }
        let missed = update == .unmatched
        marker.layer?.backgroundColor = (missed ? NSColor.systemOrange : NSColor(hex: 0x167afa)).cgColor
        if missed {
            status.stringValue = "没接上，请往回滚一点"
        } else if finish.isEnabled {
            status.stringValue = upward ? "继续向上滚动" : "继续向下滚动"
        } else {
            status.stringValue = "请在框内向上或向下滚动"
        }
    }

    private func show(_ preview: CGImage?, height: CGFloat) {
        guard let preview else { return }
        let size = CGSize(width: viewport.width, height: height)
        thumbnail.image = NSImage(cgImage: preview, size: size)
        dimensions.stringValue = "\(Int(size.width)) × \(Int(height))"
        // 右边的短线标记最后一次成功采集的视口，失配时与预览一起停在原处。
        let area = thumbnail.frame
        let scale = min(area.width / size.width, area.height / height)
        let bottom = area.midY - height * scale / 2
        marker.frame = CGRect(x: area.midX + size.width * scale / 2 + 4,
                              y: bottom + (upward ? (height - viewport.height) * scale : 0),
                              width: 3, height: max(2, viewport.height * scale))
    }

    func finishing() {
        finish.isEnabled = false
        status.stringValue = "正在生成长图…"
    }

    func dismiss() {
        orderOut(nil)
        border.orderOut(nil)
    }

    @objc private func stopCapture() { onFinish() }
    @objc private func cancelCapture() { onCancel() }
}
