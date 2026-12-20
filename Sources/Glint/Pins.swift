import AppKit
import SwiftUI

final class PinPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class PinContentView: NSView {
    let image: NSImage
    var onClose: (() -> Void)?
    var onZoom: ((CGFloat) -> Void)?
    private let closeButton = NSButton(frame: .zero)

    init(image: NSImage) {
        self.image = image
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.masksToBounds = true
        layer?.backgroundColor = NSColor.black.cgColor

        closeButton.isBordered = false
        closeButton.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "关闭贴图")?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 10, weight: .bold))
        closeButton.imageScaling = .scaleProportionallyUpOrDown
        closeButton.contentTintColor = .white
        closeButton.toolTip = "关闭贴图"
        closeButton.target = self
        closeButton.action = #selector(closeClicked)
        closeButton.wantsLayer = true
        closeButton.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.45).cgColor
        closeButton.layer?.cornerRadius = 10
        closeButton.autoresizingMask = [.minXMargin, .minYMargin]
        addSubview(closeButton)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isOpaque: Bool { false }
    override var mouseDownCanMoveWindow: Bool { true }

    override func layout() {
        super.layout()
        closeButton.frame = NSRect(x: bounds.width - 27, y: bounds.height - 27, width: 20, height: 20)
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
        guard abs(delta) > 0.01 else { return }
        onZoom?(delta > 0 ? 1.09 : 1.0 / 1.09)
    }

    override func magnify(with event: NSEvent) {
        onZoom?(1 + event.magnification)
    }

    @objc private func closeClicked() {
        onClose?()
    }
}

final class PinManager: NSObject, NSWindowDelegate {
    static let maxPins = 5
    static let budgetBytes = 24 * 1024 * 1024

    var onPinsChanged: (([PinInfo]) -> Void)?
    var onNote: ((String) -> Void)?

    private struct Entry {
        let info: PinInfo
        let panel: PinPanel
    }

    private var entries: [Entry] = []
    private var nextIndex = 1
    private var cascadeIndex = 0
    private var hidden = false

    @discardableResult
    func pin(_ cgImage: CGImage, source: String = "贴图") -> PinInfo? {
        guard entries.count < Self.maxPins else {
            onNote?("最多同时保留 \(Self.maxPins) 张贴图，请先关闭一张")
            return nil
        }
        let pixelW = cgImage.width
        let pixelH = cgImage.height
        guard pixelW > 0, pixelH > 0 else {
            onNote?("图像尺寸无效，无法贴图")
            return nil
        }

        let screen = NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let scale = screen?.backingScaleFactor ?? 2
        let logicalW = max(1, CGFloat(pixelW) / scale)
        let logicalH = max(1, CGFloat(pixelH) / scale)
        let maxW = visible.width * 0.8
        let maxH = visible.height * 0.8
        let fit = min(1, maxW / logicalW, maxH / logicalH)
        let size = NSSize(width: max(60, logicalW * fit), height: max(30, logicalH * fit))

        let frame = NSRect(x: 0, y: 0, width: size.width, height: size.height)
        let panel = PinPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.delegate = self

        let nsImage = NSImage(cgImage: cgImage, size: NSSize(width: logicalW, height: logicalH))
        let content = PinContentView(image: nsImage)
        content.frame = NSRect(origin: .zero, size: size)
        content.autoresizingMask = [.width, .height]

        let index = nextIndex
        nextIndex += 1
        let title = "\(source) #\(index)"
        let bytes = cgImage.bytesPerRow > 0 ? cgImage.bytesPerRow * cgImage.height : pixelW * pixelH * 4
        let info = PinInfo(id: UUID(), title: title, width: pixelW, height: pixelH, bytes: bytes)

        content.onClose = { [weak self] in self?.close(id: info.id) }
        content.onZoom = { [weak self] factor in self?.zoom(id: info.id, factor: factor) }
        panel.contentView = content

        let offset = CGFloat(cascadeIndex % 5) * 24
        cascadeIndex += 1
        let x = visible.midX - size.width / 2 + offset
        let y = visible.midY - size.height / 2 - offset
        panel.setFrameOrigin(NSPoint(x: x, y: y))
        panel.orderFrontRegardless()

        entries.append(Entry(info: info, panel: panel))
        hidden = false
        onPinsChanged?(entries.map(\.info))
        onNote?("已生成\(title) · 滚轮缩放 · 拖动移动")
        return info
    }

    func close(id: UUID) {
        guard let index = entries.firstIndex(where: { $0.info.id == id }) else { return }
        let entry = entries.remove(at: index)
        entry.panel.orderOut(nil)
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
            entry.panel.orderOut(nil)
            entry.panel.delegate = nil
        }
        entries.removeAll()
        hidden = false
        onPinsChanged?([])
        onNote?("已关闭全部 \(count) 张贴图")
    }

    func toggleVisibility() {
        guard !entries.isEmpty else {
            onNote?("没有贴图可显示")
            return
        }
        hidden.toggle()
        for entry in entries {
            if hidden {
                entry.panel.orderOut(nil)
            } else {
                entry.panel.orderFrontRegardless()
            }
        }
        onNote?(hidden ? "已隐藏 \(entries.count) 张贴图" : "已显示 \(entries.count) 张贴图")
    }

    func shutdown() {
        for entry in entries {
            entry.panel.orderOut(nil)
            entry.panel.delegate = nil
        }
        entries.removeAll()
    }

    private func zoom(id: UUID, factor: CGFloat) {
        guard let entry = entries.first(where: { $0.info.id == id }), let content = entry.panel.contentView else { return }
        let frame = entry.panel.frame
        guard frame.width > 1, frame.height > 1 else { return }
        let screen = entry.panel.screen ?? NSScreen.main
        let visible = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let minWidth: CGFloat = 60
        let maxWidth: CGFloat = max(visible.width * 1.5, 640)
        let targetWidth = min(max(frame.width * factor, minWidth), maxWidth)
        guard targetWidth != frame.width else { return }
        let aspect = frame.height / frame.width
        let targetHeight = targetWidth * aspect
        let newFrame = NSRect(
            x: frame.minX,
            y: frame.maxY - targetHeight,
            width: targetWidth,
            height: targetHeight
        )
        entry.panel.setFrame(newFrame, display: true)
        content.needsDisplay = true
    }
}
