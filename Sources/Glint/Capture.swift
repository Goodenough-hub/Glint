import AppKit
import UniformTypeIdentifiers
import ScreenCaptureKit
import GlintCore

private enum CaptureError: LocalizedError {
    case noDisplay
    case emptyImage
    case cropFailed

    var errorDescription: String? {
        switch self {
        case .noDisplay: return "未找到对应显示器"
        case .emptyImage: return "捕获结果为空"
        case .cropFailed: return "截图裁切失败"
        }
    }
}

final class CaptureOverlayWindow: NSPanel {
    override var canBecomeKey: Bool { !ignoresMouseEvents }
    override var canBecomeMain: Bool { false }

    convenience init(frame: CGRect) {
        // 可以接收快捷键和文字输入，但不接管前台应用的菜单栏。
        self.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isReleasedWhenClosed = false
        acceptsMouseMovedEvents = true
    }

    func configureBorder(width: CGFloat, radius: CGFloat) {
        ignoresMouseEvents = true
        animationBehavior = .none
        contentView?.wantsLayer = true
        guard let layer = contentView?.layer else { return }
        layer.borderColor = NSColor(hex: 0x167afa).cgColor
        layer.borderWidth = width
        layer.cornerRadius = radius
    }

    func previewScreen() async throws {
        try Task.checkCancellation()
        configureBorder(width: 3, radius: 12)
        guard let layer = contentView?.layer else { return }
        layer.opacity = 0

        let pulse = CAKeyframeAnimation(keyPath: "opacity")
        pulse.values = [0, 1, 1, 0]
        pulse.keyTimes = [0, 0.3, 0.6, 1]
        pulse.duration = 0.22
        layer.add(pulse, forKey: "screenPreview")
        orderFrontRegardless()
        defer { orderOut(nil) }
        try await Task.sleep(for: .seconds(pulse.duration))
    }
}

final class CaptureController {
    let state: AppState
    let pinManager: PinManager

    private var overlayWindow: CaptureOverlayWindow?
    private var keyMonitor: Any?
    private var cursorPushed = false
    private var lastRegion: CaptureTarget?
    private var hover: WindowHover?
    private var task: Task<Void, Never>?
    private var hud: CaptureHUD?
    private var scroll: ScrollCapture?
    private var scrollPanel: ScrollPreviewPanel?
    private var recorder: RegionRecorder?
    private var liveMode: CaptureAction?
    private var stopping = false
    private var savePanel: NSSavePanel?
    private var recordingFile: URL?
    private var isOverlayActive: Bool { overlayWindow != nil }

    init(state: AppState, pinManager: PinManager) {
        self.state = state
        self.pinManager = pinManager
    }

    // MARK: - Entry points

    func perform(_ action: CaptureAction) {
        if action == .pinClipboard { pinFromClipboard(); return }
        if liveMode == action { stopLiveCapture(); return }
        guard task == nil, hover == nil, !isOverlayActive, liveMode == nil, savePanel == nil else {
            NSSound.beep()
            return
        }
        hideHUD()
        guard ensureScreenPermission() else { return }
        if action == .window { pickWindow(); return }

        let target = lastRegion
        let screen: NSScreen
        if action == .repeatRegion {
            guard let target else { feedback("还没有选区，请先完成一次区域截图"); return }
            guard let original = NSScreen.screens.first(where: {
                target.matches(displayID: screenNumber(for: $0), pointSize: $0.frame.size)
            }) else { feedback("原屏幕不可用或分辨率已改变，请重新框选"); return }
            screen = original
        } else {
            guard let current = screenAtMouse() else { feedback("没有可用屏幕"); return }
            screen = current
        }
        guard let id = screenNumber(for: screen) else { feedback("未找到对应显示器"); return }
        let size = screen.frame.size
        if action == .delay {
            hud = CaptureHUD(screen: screen, message: "准备截图…", onCancel: { [weak self] in self?.cancelActiveCapture() })
        }
        task = Task { @MainActor in
            do {
                if action == .delay {
                    try await CaptureCountdown.run(seconds: state.preferences.capture.delay.rawValue, tick: {
                        hud?.update("\($0) 秒后截取当前屏幕")
                    })
                    hideHUD()
                } else if action == .screen {
                    try await CaptureOverlayWindow(frame: screen.frame).previewScreen()
                    try Task.checkCancellation()
                }
                let image = try await Self.captureDisplayImage(screenNumber: id, scale: screen.backingScaleFactor)
                try Task.checkCancellation()
                guard let current = NSScreen.screens.first(where: { screenNumber(for: $0) == id && $0.frame.size == size }) else {
                    throw CaptureError.noDisplay
                }
                task = nil
                switch action {
                case .screen, .delay:
                    finishScreenshot(image, title: "当前屏截图")
                case .repeatRegion:
                    guard let target, let cropped = target.crop(image) else { throw CaptureError.cropFailed }
                    finishScreenshot(cropped, title: "上一次区域", target: target)
                default:
                    presentOverlay(image: image, screen: current, mode: action)
                }
            } catch {
                guard !Task.isCancelled else { return }
                task = nil
                feedback("截图失败：\(error.localizedDescription)")
            }
        }
    }

    private func pinFromClipboard() {
        guard let image = Self.readImageFromPasteboard() else {
            note("剪贴板中没有图像")
            return
        }
        _ = pinManager.pin(image, source: "剪贴板")
    }

    func prepareForSleep() {
        // 用户已经点了完成。休眠不能替用户取消文件封装或保存面板。
        guard savePanel == nil, !stopping else { return }
        cancelActiveCapture()
    }

    func cancelActiveCapture() {
        task?.cancel()
        task = nil
        hover?.dismiss()
        hover = nil
        dismissOverlay()
        let oldScroll = scroll
        let oldRecorder = recorder
        clearLiveCapture()
        oldScroll?.cancel()
        oldRecorder?.cancel()
        let panel = savePanel
        savePanel = nil
        panel?.cancel(nil)
        if let recordingFile { try? FileManager.default.removeItem(at: recordingFile) }
        recordingFile = nil
        note("已取消捕获")
    }

    // MARK: - Screen capture

    static func openScreenPermissionSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    private func ensureScreenPermission() -> Bool {
        if CGPreflightScreenCaptureAccess() {
            return true
        }
        _ = CGRequestScreenCaptureAccess()
        note("需要屏幕录制权限：请在 系统设置 › 隐私与安全性 › 屏幕录制 中勾选 Glint 后重试")
        Self.openScreenPermissionSettings()
        return false
    }

    private func screenAtMouse() -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main ?? NSScreen.screens.first
    }

    private func screenNumber(for screen: NSScreen) -> CGDirectDisplayID? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    private static func captureDisplayImage(screenNumber: CGDirectDisplayID, scale: CGFloat) async throws -> CGImage {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == screenNumber }) else { throw CaptureError.noDisplay }

        let ownPid = getpid()
        let ownWindows = content.windows.filter { $0.owningApplication?.processID == ownPid }
        let filter = SCContentFilter(display: display, excludingWindows: ownWindows)
        let config = SCStreamConfiguration()
        let mode = CGDisplayCopyDisplayMode(display.displayID)
        let pixelWidth = mode.map { Int($0.pixelWidth) } ?? Int((CGFloat(display.width) * scale).rounded())
        let pixelHeight = mode.map { Int($0.pixelHeight) } ?? Int((CGFloat(display.height) * scale).rounded())
        config.width = max(1, pixelWidth)
        config.height = max(1, pixelHeight)
        config.showsCursor = false
        config.scalesToFit = false
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        guard image.width > 0, image.height > 0 else { throw CaptureError.emptyImage }
        return image
    }

    // MARK: - Region overlay

    func presentOverlay(image: CGImage, screen: NSScreen, mode: CaptureAction) {
        guard !isOverlayActive, let id = screenNumber(for: screen) else { return }
        let frame = screen.frame

        let window = CaptureOverlayWindow(frame: frame)
        let destination = state.preferences.capture.afterCapture.regionDestination
        let view = CaptureOverlayView(image: image, frame: CGRect(origin: .zero, size: frame.size),
                                      mode: mode, editable: destination == nil)
        view.onSelection = { [weak self, weak window] rect, marks, requested in
            guard let self, let window, self.overlayWindow === window,
                  let target = CaptureTarget(displayID: id, pointSize: frame.size, selection: rect) else { return }
            self.dismissOverlay()
            switch mode {
            case .ocr:
                self.recognizeText(image: target.crop(image), screen: screen)
            case .scroll, .video, .gif:
                let pixels = target.pixels(in: CGSize(width: image.width, height: image.height))
                self.startLiveCapture(mode, target: target, pixels: pixels, screen: screen)
            default:
                guard let cropped = target.crop(image, marks: marks) else { self.feedback("截图裁切失败"); return }
                self.finishScreenshot(cropped, title: "区域截图", destination: requested ?? destination, target: target)
            }
        }
        view.onCancel = { [weak self] in
            self?.cancelSelection()
        }
        view.onPickWindow = { [weak self] in
            self?.dismissOverlay()
            self?.pickWindow()
        }
        window.contentView = view
        window.setFrame(frame, display: true)
        overlayWindow = window

        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(view)
        NSCursor.crosshair.push()
        cursorPushed = true

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) { [weak view] event in
            view?.handleKey(event) == true ? nil : event
        }
    }

    private func finishScreenshot(_ image: CGImage, title: String,
                                  destination: CapturePreferences.Destination? = nil,
                                  target: CaptureTarget? = nil, scrollScreen: NSScreen? = nil) {
        let result = state.preferences.capture.destination(destination, pinCount: pinManager.count)
        switch result {
        case .copy:
            if let scrollScreen {
                copyLongImage(image, screen: scrollScreen)
            } else if copyImage(image, title: title), let target {
                lastRegion = target
            }
        case .pin:
            let frame = target.flatMap { target in
                NSScreen.screens.first { target.matches(displayID: screenNumber(for: $0), pointSize: $0.frame.size) }
                    .map { target.frame(on: $0.frame) }
            }
            if pinManager.pin(image, source: title, at: frame) != nil, let target { lastRegion = target }
        case .save, .saveAs:
            saveScreenshot(image, target: target, pinLimitReached: result == .saveAs)
        }
    }

    private var defaultDirectory: URL? {
        guard let directory = state.preferences.capture.folder.directory else { return nil }
        return FileManager.default.urls(for: directory, in: .userDomainMask).first
    }

    private func saveScreenshot(_ image: CGImage, target: CaptureTarget?, pinLimitReached: Bool) {
        let format = state.preferences.capture.imageFormat
        let directory = pinLimitReached ? nil : defaultDirectory
        let stem = Self.defaultFileStem()
        task = Task { @MainActor in
            defer { if !Task.isCancelled { task = nil } }
            let data = await Task.detached(priority: .userInitiated) { format.encode(image) }.value
            guard !Task.isCancelled else { return }
            guard let data else { feedback("生成截图文件失败"); return }
            guard let directory else {
                askWhereToSave(data, format: format, stem: stem, target: target, pinLimitReached: pinLimitReached)
                return
            }
            do {
                let url = try await Task.detached(priority: .userInitiated) {
                    try format.save(data, in: directory, stem: stem)
                }.value
                if !Task.isCancelled { savedScreenshot(url, target: target) }
            } catch {
                if !Task.isCancelled { feedback("保存失败：\(error.localizedDescription)") }
            }
        }
    }

    private func askWhereToSave(_ data: Data, format: CapturePreferences.ImageFormat,
                                stem: String, target: CaptureTarget?, pinLimitReached: Bool) {
        let panel = NSSavePanel()
        savePanel = panel
        panel.allowedContentTypes = [format.contentType]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = "\(stem).\(format.rawValue)"
        panel.title = "保存截图"
        if pinLimitReached { panel.message = "已有 \(CapturePreferences.maxPins) 张贴图，无法再贴图。可将这张截图另存为文件。" }
        NSApp.activate(ignoringOtherApps: true)
        panel.begin { [weak self] response in
            guard let self, self.savePanel === panel else { return }
            self.savePanel = nil
            guard response == .OK, let url = panel.url else { return }
            do {
                // 同名替换必须经系统保存面板确认。
                try data.write(to: url, options: .atomic)
                self.savedScreenshot(url, target: target)
            } catch {
                self.feedback("保存失败：\(error.localizedDescription)")
            }
        }
    }

    private func savedScreenshot(_ url: URL, target: CaptureTarget?) {
        if let target { lastRegion = target }
        feedback("已保存截图到 \(url.lastPathComponent)")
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
        overlayWindow?.orderOut(nil)
        overlayWindow = nil
        if cursorPushed {
            NSCursor.pop()
            cursorPushed = false
        }
    }

    // MARK: - OCR and live capture

    private func recognizeText(image: CGImage?, screen: NSScreen) {
        guard let image else { feedback("截图裁切失败"); return }
        hud = CaptureHUD(screen: screen, message: "正在本机识别文字…", onCancel: { [weak self] in self?.cancelActiveCapture() })
        task = Task { @MainActor in
            defer { if !Task.isCancelled { task = nil } }
            do {
                let text = try await TextCapture.recognize(image, language: state.preferences.capture.language)
                try Task.checkCancellation()
                guard !text.isEmpty else { feedback("未识别到文字，剪贴板未更改"); return }
                let board = NSPasteboard.general
                board.clearContents()
                feedback(board.setString(text, forType: .string) ? "已复制 \(text.count) 个字符" : "写入剪贴板失败")
            } catch {
                if !Task.isCancelled { feedback("识别失败：\(error.localizedDescription)") }
            }
        }
    }

    private func startLiveCapture(_ mode: CaptureAction, target: CaptureTarget, pixels: CGRect?, screen: NSScreen) {
        guard let pixels, target.matches(displayID: screenNumber(for: screen), pointSize: screen.frame.size) else {
            feedback("屏幕已改变，请重新框选")
            return
        }
        liveMode = mode
        let finish: () -> Void = { [weak self] in self?.stopLiveCapture() }
        let cancel: () -> Void = { [weak self] in self?.cancelActiveCapture() }
        if mode == .scroll {
            let panel = ScrollPreviewPanel(selection: target.frame(on: screen.frame), screen: screen,
                                           pixelSize: pixels.size, onFinish: finish, onCancel: cancel)
            scrollPanel = panel
            let session = ScrollCapture()
            scroll = session
            session.start(displayID: target.displayID, sourceRect: target.sourceRect, pixelSize: pixels.size,
                          onUpdate: { [weak panel] update, preview in panel?.update(update, preview: preview) }) {
                [weak self, weak session] result in
                guard let self, let session, self.scroll === session else { return }
                self.clearLiveCapture()
                switch result {
                case .success(let image): self.finishScreenshot(image, title: "长图", scrollScreen: screen)
                case .failure(let error): self.feedback(error.localizedDescription)
                }
            }
        } else {
            hud = CaptureHUD(screen: screen, message: "正在准备\(mode.title)…", onFinish: finish, onCancel: cancel)
            let status: (String) -> Void = { [weak hud] message in hud?.update(message) }
            let session = RegionRecorder()
            recorder = session
            session.start(displayID: target.displayID, sourceRect: target.sourceRect, pixelSize: pixels.size,
                          gif: mode == .gif, preferences: state.preferences.capture,
                          onStatus: status) { [weak self, weak session] result in
                guard let self, let session, self.recorder === session else {
                    if case .success(let file) = result { try? FileManager.default.removeItem(at: file) }
                    return
                }
                self.clearLiveCapture()
                switch result {
                case .success(let file): self.saveRecording(file, gif: mode == .gif)
                case .failure(let error): self.feedback(error.localizedDescription)
                }
            }
        }
    }

    private func stopLiveCapture() {
        guard !stopping else { return }
        stopping = true
        hud?.finishing()
        scrollPanel?.finishing()
        scroll?.stop()
        recorder?.stop()
    }

    private func clearLiveCapture() {
        hideHUD()
        scrollPanel?.dismiss()
        scrollPanel = nil
        liveMode = nil
        stopping = false
        recorder = nil
        scroll = nil
    }

    private func copyLongImage(_ image: CGImage, screen: NSScreen) {
        hud = CaptureHUD(screen: screen, message: "正在生成长图…")
        task = Task { @MainActor in
            let data = await Task.detached(priority: .userInitiated) {
                NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
            }.value
            guard !Task.isCancelled else { return }
            task = nil
            guard let data else { feedback("生成长图失败"); return }
            copyPNG(data, message: "已复制长图 (\(image.width)×\(image.height))", showHUD: true)
        }
    }

    private func saveRecording(_ file: URL, gif: Bool) {
        recordingFile = file
        let panel = NSSavePanel()
        savePanel = panel
        panel.allowedContentTypes = [gif ? .gif : .mpeg4Movie]
        if let defaultDirectory { panel.directoryURL = defaultDirectory }
        panel.nameFieldStringValue = Self.defaultFileStem() + (gif ? ".gif" : ".mp4")
        panel.title = gif ? "保存 GIF" : "保存录屏"
        NSApp.activate(ignoringOtherApps: true)
        panel.begin { [weak self] response in
            guard let self, self.savePanel === panel else { return }
            self.savePanel = nil
            self.recordingFile = nil
            let manager = FileManager.default
            guard response == .OK, let url = panel.url else {
                try? manager.removeItem(at: file)
                return
            }
            do {
                if manager.fileExists(atPath: url.path) {
                    _ = try manager.replaceItemAt(url, withItemAt: file)
                } else {
                    try manager.moveItem(at: file, to: url)
                }
                self.feedback("已保存 \(url.lastPathComponent)")
            } catch {
                let alert = NSAlert(error: error)
                alert.informativeText = "保存失败，请重新选择位置。\n\(error.localizedDescription)"
                alert.runModal()
                self.saveRecording(file, gif: gif)
            }
        }
    }

    // MARK: - Window picker

    private func pickWindow() {
        let picker = WindowHover()
        hover = picker
        picker.show(onSelect: { [weak self] id in
            self?.hover?.dismiss()
            self?.hover = nil
            self?.selectWindow(id: id)
        }, onRegion: { [weak self] in
            self?.hover?.dismiss()
            self?.hover = nil
            self?.perform(.region)
        }, onCancel: { [weak self] in self?.cancelActiveCapture() })
    }

    private func selectWindow(id: CGWindowID) {
        task = Task { @MainActor in
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
                try Task.checkCancellation()
                guard let window = content.windows.first(where: { $0.windowID == id }) else {
                    task = nil
                    feedback("窗口已关闭或不可见")
                    return
                }
                let filter = SCContentFilter(desktopIndependentWindow: window)
                let scale = CGFloat(filter.pointPixelScale)
                let config = SCStreamConfiguration()
                config.width = max(1, Int((window.frame.width * scale).rounded()))
                config.height = max(1, Int((window.frame.height * scale).rounded()))
                config.showsCursor = false
                config.scalesToFit = false
                let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
                try Task.checkCancellation()
                task = nil
                finishScreenshot(image, title: "窗口截图")
            } catch {
                guard !Task.isCancelled else { return }
                task = nil
                feedback("窗口截图失败：\(error.localizedDescription)")
            }
        }
    }

    // MARK: - Pasteboard & notes

    @discardableResult
    private func copyImage(_ image: CGImage, title: String) -> Bool {
        let bitmap = NSBitmapImageRep(cgImage: image)
        guard let png = bitmap.representation(using: .png, properties: [:]) else {
            feedback("生成 PNG 失败")
            return false
        }
        return copyPNG(png, tiff: bitmap.representation(using: .tiff, properties: [:]),
                       message: "已复制\(title) (\(image.width)×\(image.height))")
    }

    @discardableResult
    private func copyPNG(_ data: Data, tiff: Data? = nil, message: String, showHUD: Bool = false) -> Bool {
        let item = NSPasteboardItem()
        guard item.setData(data, forType: .png) else { feedback("写入剪贴板失败"); return false }
        if let tiff { item.setData(tiff, forType: .tiff) }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        guard pasteboard.writeObjects([item]) else { feedback("写入剪贴板失败"); return false }
        if showHUD { feedback(message) } else { note(message) }
        return true
    }

    private func hideHUD() {
        hud?.orderOut(nil)
        hud = nil
    }

    private func feedback(_ message: String) {
        hideHUD()
        note(message)
        guard let screen = screenAtMouse() else { return }
        let banner = CaptureHUD(screen: screen, message: message)
        hud = banner
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self, weak banner] in
            if self?.hud === banner { self?.hideHUD() }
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

    private static func defaultFileStem() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return "Glint-\(formatter.string(from: Date()))"
    }

    private func note(_ text: String) {
        if Thread.isMainThread {
            state.postNote(text)
        } else {
            DispatchQueue.main.async { [weak self] in self?.state.postNote(text) }
        }
    }
}
