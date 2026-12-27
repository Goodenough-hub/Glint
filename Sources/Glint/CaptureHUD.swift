import AppKit

/// 不抢走正在录制或滚动的应用的键盘焦点。
final class CaptureHUD: NSPanel {
    private let status = NSTextField(labelWithString: "")
    private let finish = NSButton(title: "完成", target: nil, action: nil)
    private let cancel = NSButton(title: "取消", target: nil, action: nil)
    private let onFinish: (() -> Void)?
    private let onCancel: (() -> Void)?

    init(screen: NSScreen, message: String, onFinish: (() -> Void)? = nil, onCancel: (() -> Void)? = nil) {
        self.onFinish = onFinish
        self.onCancel = onCancel
        let visible = screen.visibleFrame
        let width: CGFloat = onFinish == nil ? 344 : 438
        super.init(contentRect: NSRect(x: visible.midX - width / 2, y: visible.maxY - 62, width: width, height: 44),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        isMovableByWindowBackground = true
        hidesOnDeactivate = false
        level = .screenSaver
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let surface = NSVisualEffectView()
        surface.material = .hudWindow
        surface.state = .active
        surface.wantsLayer = true
        surface.layer?.cornerRadius = 12
        surface.layer?.masksToBounds = true
        contentView = surface
        status.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        status.lineBreakMode = .byTruncatingTail
        status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        status.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let row = NSStackView(views: [status])
        row.spacing = 8
        if onFinish != nil {
            finish.target = self
            finish.action = #selector(stopCapture)
            finish.bezelColor = .controlAccentColor
            row.addArrangedSubview(finish)
        }
        if onCancel != nil {
            cancel.target = self
            cancel.action = #selector(cancelCapture)
            row.addArrangedSubview(cancel)
        } else {
            ignoresMouseEvents = true
        }
        row.translatesAutoresizingMaskIntoConstraints = false
        surface.addSubview(row)
        NSLayoutConstraint.activate([
            row.centerYAnchor.constraint(equalTo: surface.centerYAnchor),
            row.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 14),
            row.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -14),
        ])
        update(message)
        orderFrontRegardless()
    }

    func update(_ text: String) {
        status.stringValue = text
        status.toolTip = text
    }

    func finishing() {
        finish.isEnabled = false
        update("正在生成文件…")
    }

    @objc private func stopCapture() { onFinish?() }
    @objc private func cancelCapture() { onCancel?() }
}
