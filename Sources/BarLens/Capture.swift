import AppKit
import SwiftUI
import UniformTypeIdentifiers
import ScreenCaptureKit
import BarLensCore

private enum CaptureError: LocalizedError {
    case noScreen
    case noDisplay
    case emptyImage
    case cropFailed

    var errorDescription: String? {
        switch self {
        case .noScreen: return "没有可用屏幕"
        case .noDisplay: return "未找到对应显示器"
        case .emptyImage: return "捕获结果为空"
        case .cropFailed: return "截图裁切失败"
        }
    }
}

final class CaptureOverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class CaptureActionPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class WindowPickerPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class CaptureOverlayView: NSView {
    var onSelection: ((CGRect) -> Void)?
    var onCancel: (() -> Void)?

    var selectionEnabled = true {
        didSet { needsDisplay = true }
    }

    private let image: NSImage
    private var selection = CGRect.zero
    private var dragStart: NSPoint?

    init(image: CGImage, frame: NSRect) {
        self.image = NSImage(cgImage: image, size: frame.size)
        super.init(frame: frame)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isOpaque: Bool { false }
    override var acceptsFirstResponder: Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: selectionEnabled ? .crosshair : .arrow)
    }

    override func mouseDown(with event: NSEvent) {
        guard selectionEnabled else { return }
        window?.makeFirstResponder(self)
        let point = convert(event.locationInWindow, from: nil)
        dragStart = point
        selection = .zero
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard selectionEnabled, let start = dragStart else { return }
        let point = convert(event.locationInWindow, from: nil)
        selection = CGRect(
            x: min(start.x, point.x),
            y: min(start.y, point.y),
            width: abs(point.x - start.x),
            height: abs(point.y - start.y)
        )
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard selectionEnabled, let start = dragStart else { return }
        dragStart = nil
        let point = convert(event.locationInWindow, from: nil)
        let rect = CGRect(
            x: min(start.x, point.x),
            y: min(start.y, point.y),
            width: abs(point.x - start.x),
            height: abs(point.y - start.y)
        ).intersection(bounds)
        guard rect.width >= 4, rect.height >= 4 else {
            selection = .zero
            needsDisplay = true
            return
        }
        selection = rect
        needsDisplay = true
        selectionEnabled = false
        window?.invalidateCursorRects(for: self)
        onSelection?(rect)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            onCancel?()
        } else {
            super.keyDown(with: event)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let bounds = self.bounds
        image.draw(in: bounds)

        NSColor.black.withAlphaComponent(0.36).setFill()
        NSBezierPath(rect: bounds).fill()

        if selection.width > 0, selection.height > 0 {
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(rect: selection).addClip()
            image.draw(in: bounds)
            NSGraphicsContext.restoreGraphicsState()

            NSColor.white.withAlphaComponent(0.95).setStroke()
            let border = NSBezierPath(rect: selection.insetBy(dx: 0.75, dy: 0.75))
            border.lineWidth = 1.5
            border.stroke()

            drawSizeLabel(for: selection)
        }
    }

    private func drawSizeLabel(for rect: CGRect) {
        let text = "\(Int(rect.width.rounded())) × \(Int(rect.height.rounded()))"
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold),
            .foregroundColor: NSColor.white,
        ]
        let textSize = (text as NSString).size(withAttributes: attributes)
        let padX: CGFloat = 6
        let padY: CGFloat = 3
        let boxSize = CGSize(width: textSize.width + padX * 2, height: textSize.height + padY * 2)
        var origin = CGPoint(x: rect.minX, y: rect.maxY + 6)
        if origin.y + boxSize.height > bounds.maxY - 4 {
            origin.y = rect.maxY - boxSize.height - 6
        }
        origin.x = min(max(4, origin.x), max(4, bounds.maxX - boxSize.width - 4))
        origin.y = min(max(4, origin.y), max(4, bounds.maxY - boxSize.height - 4))
        let box = CGRect(origin: origin, size: boxSize)
        NSColor.black.withAlphaComponent(0.72).setFill()
        NSBezierPath(roundedRect: box, xRadius: 5, yRadius: 5).fill()
        (text as NSString).draw(
            at: CGPoint(x: box.minX + padX, y: box.minY + padY),
            withAttributes: attributes
        )
    }
}

struct CaptureActionBar: View {
    let onCopy: () -> Void
    let onPin: () -> Void
    let onSave: () -> Void
    let onCancel: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            barButton(title: "复制", icon: "doc.on.doc", action: onCopy)
            barButton(title: "贴图", icon: "pin", action: onPin)
            barButton(title: "保存", icon: "square.and.arrow.down", action: onSave)
            barButton(title: "取消", icon: "xmark", action: onCancel)
        }
        .fixedSize()
        .padding(6)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.black.opacity(0.82))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.7)
        )
    }

    private func barButton(title: String, icon: String, action: @escaping () -> Void) -> some View {
        HoverButton(
            action: action,
            baseBackground: .clear,
            hoverBackground: Color.white.opacity(0.18),
            cornerRadius: 7
        ) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .fixedSize()
            }
            .fixedSize()
            .foregroundStyle(Color.white)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
        }
    }
}

struct WindowChoice: Identifiable {
    let id: CGWindowID
    let title: String
    let appName: String
    let frame: CGRect
}

struct WindowPickerView: View {
    let windows: [WindowChoice]
    let onSelect: (CGWindowID) -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("选择窗口")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.front)
                Spacer()
                HoverButton(action: onCancel) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.sub)
                        .frame(width: 24, height: 24)
                }
            }
            if windows.isEmpty {
                Text("没有可捕获的可见窗口")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.sub)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 24)
            } else {
                ScrollView {
                    LazyVStack(spacing: 3) {
                        ForEach(windows) { choice in
                            WindowPickRow(choice: choice) {
                                onSelect(choice.id)
                            }
                        }
                    }
                }
                .frame(maxHeight: 330)
            }
            Text("仅显示屏幕上有标题的普通窗口 · Esc 取消")
                .font(.system(size: 10.5))
                .foregroundStyle(Theme.sub)
        }
        .padding(14)
        .frame(width: 420)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Theme.sheet)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Theme.line.opacity(0.6), lineWidth: 0.8)
        )
    }
}

struct WindowPickRow: View {
    let choice: WindowChoice
    let action: () -> Void
    @HoverFlag private var hovering

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "macwindow")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(hovering ? Theme.key : Theme.front)
                    .frame(width: 20)
                VStack(alignment: .leading, spacing: 1) {
                    Text(choice.title)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(hovering ? Theme.key : Theme.front)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text("\(choice.appName) · \(Int(choice.frame.width.rounded()))×\(Int(choice.frame.height.rounded()))")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.sub)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Text("捕获")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(hovering ? Theme.key : Theme.sub)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(hovering ? Theme.tint : Theme.soft.opacity(0.45))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

final class CaptureController {
    let state: AppState
    let pinManager: PinManager

    private var overlayWindow: CaptureOverlayWindow?
    private var overlayView: CaptureOverlayView?
    private var actionPanel: CaptureActionPanel?
    private var actionHosting: NSHostingView<CaptureActionBar>?
    private var keyMonitor: Any?
    private var cursorPushed = false
    private var fullImage: CGImage?
    private var screenPointSize = CGSize.zero
    private var screenFrame = CGRect.zero
    private var pendingSelection = CGRect.zero
    private var pickerPanel: WindowPickerPanel?
    private var pickerHosting: NSHostingView<WindowPickerView>?
    private var pickerKeyMonitor: Any?
    private var pickerWindows: [CGWindowID: SCWindow] = [:]
    private var isOverlayActive: Bool { overlayWindow != nil || actionPanel != nil }

    init(state: AppState, pinManager: PinManager) {
        self.state = state
        self.pinManager = pinManager
    }

    // MARK: - Entry points

    func captureRegion() {
        guard !isOverlayActive else { return }
        guard ensureScreenPermission() else { return }
        guard let screen = screenAtMouse() else {
            note("没有可用屏幕")
            return
        }
        note("正在冻结当前屏幕…")
        let targetNumber = screenNumber(for: screen)
        let frame = screen.frame
        Task { [weak self] in
            do {
                let image = try await Self.captureDisplayImage(screenNumber: targetNumber, pointFrame: frame)
                DispatchQueue.main.async {
                    self?.presentOverlay(image: image, screen: screen)
                }
            } catch {
                DispatchQueue.main.async {
                    self?.note("截屏失败：\(error.localizedDescription)")
                }
            }
        }
    }

    func captureScreen() {
        guard !isOverlayActive else { return }
        guard ensureScreenPermission() else { return }
        guard let screen = screenAtMouse() else {
            note("没有可用屏幕")
            return
        }
        note("正在捕获当前屏幕…")
        let targetNumber = screenNumber(for: screen)
        let frame = screen.frame
        Task { [weak self] in
            do {
                let image = try await Self.captureDisplayImage(screenNumber: targetNumber, pointFrame: frame)
                DispatchQueue.main.async {
                    self?.writeToClipboard(image)
                    self?.note("已复制当前屏截图 (\(image.width)×\(image.height)) 到剪贴板")
                }
            } catch {
                DispatchQueue.main.async {
                    self?.note("截屏失败：\(error.localizedDescription)")
                }
            }
        }
    }

    func captureWindow() {
        guard !isOverlayActive else { return }
        guard ensureScreenPermission() else { return }
        note("正在读取窗口列表…")
        Task { [weak self] in
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                let currentPid = getpid()
                let windows = content.windows.filter { window in
                    guard window.isOnScreen, window.windowLayer == 0, let app = window.owningApplication else { return false }
                    guard app.processID != currentPid else { return false }
                    guard let title = window.title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else { return false }
                    return window.frame.width >= 24 && window.frame.height >= 24
                }
                let choices = windows
                    .sorted { lhs, rhs in
                        let lArea = lhs.frame.width * lhs.frame.height
                        let rArea = rhs.frame.width * rhs.frame.height
                        if lArea != rArea { return lArea > rArea }
                        return (lhs.title ?? "") < (rhs.title ?? "")
                    }
                    .prefix(80)
                    .map { window in
                        WindowChoice(
                            id: window.windowID,
                            title: window.title ?? "未命名窗口",
                            appName: window.owningApplication?.applicationName ?? "未知应用",
                            frame: window.frame
                        )
                    }
                var table: [CGWindowID: SCWindow] = [:]
                for window in windows where table[window.windowID] == nil {
                    table[window.windowID] = window
                }
                DispatchQueue.main.async {
                    self?.presentWindowPicker(choices: Array(choices), table: table)
                }
            } catch {
                DispatchQueue.main.async {
                    self?.note("获取窗口列表失败：\(error.localizedDescription)")
                }
            }
        }
    }

    func pinFromClipboard() {
        guard let image = Self.readImageFromPasteboard() else {
            note("剪贴板中没有图像")
            return
        }
        _ = pinManager.pin(image, source: "剪贴板")
    }

    func cancelActiveCapture() {
        if isOverlayActive {
            cancelSelection()
        }
        closeWindowPicker()
    }

    // MARK: - Screen capture

    private func ensureScreenPermission() -> Bool {
        if CGPreflightScreenCaptureAccess() {
            return true
        }
        _ = CGRequestScreenCaptureAccess()
        note("需要屏幕录制权限：请在 系统设置 › 隐私与安全性 › 屏幕录制 中勾选 BarLens 后重试")
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
        return false
    }

    private func screenAtMouse() -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main ?? NSScreen.screens.first
    }

    private func screenNumber(for screen: NSScreen) -> CGDirectDisplayID? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    private static func captureDisplayImage(screenNumber: CGDirectDisplayID?, pointFrame: CGRect) async throws -> CGImage {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let display: SCDisplay
        if let screenNumber, let match = content.displays.first(where: { $0.displayID == screenNumber }) {
            display = match
        } else if let first = content.displays.first {
            display = first
        } else {
            throw CaptureError.noDisplay
        }

        let ownPid = getpid()
        let ownWindows = content.windows.filter { $0.owningApplication?.processID == ownPid }
        let filter = SCContentFilter(display: display, excludingWindows: ownWindows)
        let config = SCStreamConfiguration()
        let mode = CGDisplayCopyDisplayMode(display.displayID)
        let fallbackScale = NSScreen.screens.first(where: { screen in
            (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == display.displayID
        })?.backingScaleFactor ?? 1
        let pixelWidth = mode.map { Int($0.pixelWidth) } ?? Int((CGFloat(display.width) * fallbackScale).rounded())
        let pixelHeight = mode.map { Int($0.pixelHeight) } ?? Int((CGFloat(display.height) * fallbackScale).rounded())
        config.width = max(1, pixelWidth)
        config.height = max(1, pixelHeight)
        config.showsCursor = false
        config.scalesToFit = false
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        guard image.width > 0, image.height > 0 else { throw CaptureError.emptyImage }
        return image
    }

    // MARK: - Region overlay

    private func presentOverlay(image: CGImage, screen: NSScreen) {
        guard !isOverlayActive else { return }
        let frame = screen.frame
        fullImage = image
        screenPointSize = frame.size
        screenFrame = frame
        pendingSelection = .zero

        let window = CaptureOverlayWindow(
            contentRect: frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.level = .screenSaver
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.ignoresMouseEvents = false
        window.isReleasedWhenClosed = false

        let view = CaptureOverlayView(image: image, frame: NSRect(origin: .zero, size: frame.size))
        view.onSelection = { [weak self] rect in
            self?.showActions(for: rect)
        }
        view.onCancel = { [weak self] in
            self?.cancelSelection()
        }
        window.contentView = view
        window.setFrame(frame, display: true)
        overlayWindow = window
        overlayView = view

        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(view)
        NSApp.activate(ignoringOtherApps: true)
        NSCursor.crosshair.push()
        cursorPushed = true

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 {
                self?.cancelSelection()
                return nil
            }
            return event
        }
    }

    private func showActions(for selection: CGRect) {
        guard fullImage != nil else { return }
        pendingSelection = selection
        if let overlayView {
            overlayView.selectionEnabled = false
            overlayView.window?.invalidateCursorRects(for: overlayView)
        }

        let hosting = NSHostingView(
            rootView: CaptureActionBar(
                onCopy: { [weak self] in self?.finishCopy() },
                onPin: { [weak self] in self?.finishPin() },
                onSave: { [weak self] in self?.finishSave() },
                onCancel: { [weak self] in self?.cancelSelection() }
            )
        )
        hosting.sizingOptions = [.intrinsicContentSize]
        hosting.layoutSubtreeIfNeeded()
        let size = hosting.fittingSize
        let panel = CaptureActionPanel(
            contentRect: NSRect(x: 0, y: 0, width: max(1, ceil(size.width)), height: max(1, ceil(size.height))),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isFloatingPanel = true
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
        panel.isReleasedWhenClosed = false
        panel.contentView = hosting
        panel.setContentSize(NSSize(width: ceil(size.width), height: ceil(size.height)))

        let visible = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })?.visibleFrame
            ?? overlayWindow?.screen?.visibleFrame
            ?? screenFrame
        let globalSelection = selection.offsetBy(dx: screenFrame.minX, dy: screenFrame.minY)
        let w = ceil(size.width)
        let h = ceil(size.height)
        let x = min(max(globalSelection.midX - w / 2, visible.minX + 8), max(visible.minX + 8, visible.maxX - w - 8))
        var y = globalSelection.minY - h - 8
        if y < visible.minY + 8 {
            y = globalSelection.maxY + 8
        }
        y = min(max(y, visible.minY + 8), max(visible.minY + 8, visible.maxY - h - 8))
        panel.setFrameOrigin(NSPoint(x: x, y: y))
        self.actionHosting = hosting
        self.actionPanel = panel
        panel.makeKeyAndOrderFront(nil)
    }

    private func cropSelection() -> CGImage? {
        guard let image = fullImage else { return nil }
        guard let pixel = CaptureGeometry.pixelRect(
            selection: pendingSelection,
            pointSize: screenPointSize,
            pixelSize: CGSize(width: image.width, height: image.height)
        ) else { return nil }
        return Self.independentCrop(image, rect: pixel.cgRect)
    }

    private static func independentCrop(_ image: CGImage, rect: CGRect) -> CGImage? {
        guard let cropped = image.cropping(to: rect) else { return nil }
        let width = cropped.width
        let height = cropped.height
        guard width > 0, height > 0 else { return nil }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return cropped }
        context.interpolationQuality = .high
        context.draw(cropped, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage() ?? cropped
    }

    private func finishCopy() {
        guard let cropped = cropSelection() else {
            dismissOverlay()
            note("截图裁切失败")
            return
        }
        dismissOverlay()
        writeToClipboard(cropped)
        note("已复制区域截图 (\(cropped.width)×\(cropped.height)) 到剪贴板")
    }

    private func finishPin() {
        guard let cropped = cropSelection() else {
            dismissOverlay()
            note("截图裁切失败")
            return
        }
        dismissOverlay()
        _ = pinManager.pin(cropped, source: "区域截图")
    }

    private func finishSave() {
        guard let cropped = cropSelection() else {
            dismissOverlay()
            note("截图裁切失败")
            return
        }
        let rep = NSBitmapImageRep(cgImage: cropped)
        guard let png = rep.representation(using: .png, properties: [:]) else {
            dismissOverlay()
            note("生成 PNG 失败")
            return
        }
        dismissOverlay()
        NSApp.activate(ignoringOtherApps: true)

        let savePanel = NSSavePanel()
        savePanel.allowedContentTypes = [.png]
        savePanel.canCreateDirectories = true
        savePanel.nameFieldStringValue = Self.defaultFileName()
        savePanel.title = "保存截图"
        savePanel.begin { [weak self] response in
            guard response == .OK, let url = savePanel.url else { return }
            do {
                try png.write(to: url, options: .atomic)
                self?.note("已保存截图到 \(url.lastPathComponent)")
            } catch {
                self?.note("保存失败：\(error.localizedDescription)")
            }
        }
    }

    private func cancelSelection() {
        dismissOverlay()
        note("已取消截图")
    }

    private func dismissOverlay() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        actionPanel?.orderOut(nil)
        actionPanel = nil
        actionHosting = nil
        overlayWindow?.orderOut(nil)
        overlayWindow = nil
        overlayView = nil
        if cursorPushed {
            NSCursor.pop()
            cursorPushed = false
        }
        fullImage = nil
        pendingSelection = .zero
        screenPointSize = .zero
        screenFrame = .zero
    }

    // MARK: - Window picker

    private func presentWindowPicker(choices: [WindowChoice], table: [CGWindowID: SCWindow]) {
        guard !isOverlayActive else { return }
        closeWindowPicker()
        pickerWindows = table
        let view = WindowPickerView(
            windows: choices,
            onSelect: { [weak self] id in self?.selectWindow(id: id) },
            onCancel: { [weak self] in self?.closeWindowPicker() }
        )
        let hosting = NSHostingView(rootView: view)
        hosting.sizingOptions = [.intrinsicContentSize]
        hosting.layoutSubtreeIfNeeded()
        let size = hosting.fittingSize
        let width: CGFloat = 420
        let height = max(120, ceil(size.height))
        let panel = WindowPickerPanel(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isFloatingPanel = true
        panel.isReleasedWhenClosed = false
        panel.contentView = hosting
        panel.setContentSize(NSSize(width: width, height: height))

        let visible = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        panel.setFrameOrigin(NSPoint(
            x: visible.midX - width / 2,
            y: visible.midY - height / 2
        ))
        pickerHosting = hosting
        pickerPanel = panel
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        pickerKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 {
                self?.closeWindowPicker()
                return nil
            }
            return event
        }
    }

    private func closeWindowPicker() {
        if let pickerKeyMonitor {
            NSEvent.removeMonitor(pickerKeyMonitor)
            self.pickerKeyMonitor = nil
        }
        pickerPanel?.orderOut(nil)
        pickerPanel = nil
        pickerHosting = nil
        pickerWindows.removeAll()
    }

    private func selectWindow(id: CGWindowID) {
        guard let window = pickerWindows[id] else {
            closeWindowPicker()
            return
        }
        let title = window.title ?? "窗口"
        closeWindowPicker()
        note("正在捕获窗口：\(title)…")
        Task { [weak self] in
            do {
                let filter = SCContentFilter(desktopIndependentWindow: window)
                let scale = NSScreen.screens
                    .first(where: { $0.frame.intersects(window.frame) })?
                    .backingScaleFactor ?? 2
                let config = SCStreamConfiguration()
                config.width = max(1, Int((window.frame.width * scale).rounded()))
                config.height = max(1, Int((window.frame.height * scale).rounded()))
                config.showsCursor = false
                config.scalesToFit = false
                let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.writeToClipboard(image)
                    self.note("已复制窗口截图：\(title) (\(image.width)×\(image.height))")
                }
            } catch {
                DispatchQueue.main.async {
                    self?.note("窗口截图失败：\(error.localizedDescription)")
                }
            }
        }
    }

    // MARK: - Pasteboard & notes

    private func writeToClipboard(_ image: CGImage) {
        let rep = NSBitmapImageRep(cgImage: image)
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        if let png = rep.representation(using: .png, properties: [:]) {
            pasteboard.setData(png, forType: .png)
        }
        if let tiff = rep.representation(using: .tiff, properties: [:]) {
            pasteboard.setData(tiff, forType: .tiff)
        }
    }

    private static func readImageFromPasteboard() -> CGImage? {
        let pasteboard = NSPasteboard.general
        if let data = pasteboard.data(forType: .png), let rep = NSBitmapImageRep(data: data), let cg = rep.cgImage {
            return cg
        }
        if let data = pasteboard.data(forType: .tiff), let rep = NSBitmapImageRep(data: data), let cg = rep.cgImage {
            return cg
        }
        if let image = NSImage(pasteboard: pasteboard) {
            var rect = NSRect(origin: .zero, size: image.size)
            return image.cgImage(forProposedRect: &rect, context: nil, hints: nil)
        }
        return nil
    }

    private static func defaultFileName() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return "BarLens-\(formatter.string(from: Date())).png"
    }

    private func note(_ text: String) {
        if Thread.isMainThread {
            state.postNote(text)
        } else {
            DispatchQueue.main.async { [weak self] in self?.state.postNote(text) }
        }
    }
}
