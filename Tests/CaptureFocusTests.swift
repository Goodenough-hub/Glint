import AppKit
import GlintCore

// 独立运行，需要图形会话。合成底图避免读取用户桌面和请求录屏权限。
@main
struct CaptureFocusTests {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()
        let workspace = NSWorkspace.shared
        let foreground = workspace.frontmostApplication!
        // NSMenu.menuBarVisible() 反映调用进程自己的菜单，不代表前台全屏应用。
        func menuBarCount() -> Int {
            let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as! [[String: Any]]
            let level = Int(CGWindowLevelForKey(.mainMenuWindow))
            return windows.count { $0[kCGWindowLayer as String] as? Int == level }
        }
        let initialBars = menuBarCount()
        var failed = false
        let screen = NSScreen.main!
        let bitmap = CGContext(data: nil, width: Int(screen.frame.width), height: Int(screen.frame.height),
                               bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                               bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let image = bitmap.makeImage()!
        let pins = PinManager()
        let capture = CaptureController(state: AppState(), pinManager: pins)

        func checkFocus(_ step: String) {
            let until = Date().addingTimeInterval(0.25)
            while Date() < until, let event = app.nextEvent(matching: .any, until: until, inMode: .default, dequeue: true) {
                app.sendEvent(event)
            }
            let unchanged = workspace.frontmostApplication == foreground
            let bars = menuBarCount()
            print(step, "原应用在前台:", unchanged, "可见菜单栏数:", bars)
            if !unchanged || bars != initialBars { failed = true }
        }

        func key(_ value: String, _ code: UInt16) {
            let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                                         timestamp: ProcessInfo.processInfo.systemUptime,
                                         windowNumber: app.keyWindow!.windowNumber, context: nil,
                                         characters: value, charactersIgnoringModifiers: value,
                                         isARepeat: false, keyCode: code)!
            app.sendEvent(event)
        }

        func mouse(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) {
            let event = NSEvent.mouseEvent(with: type, location: CGPoint(x: x, y: y), modifierFlags: [],
                                           timestamp: ProcessInfo.processInfo.systemUptime,
                                           windowNumber: app.keyWindow!.windowNumber, context: nil,
                                           eventNumber: 1, clickCount: 1, pressure: 1)!
            app.sendEvent(event)
        }

        // 返回 true 表示右键后截图界面已关闭。
        func rightClickCancels(after action: () -> Void) -> Bool {
            capture.presentOverlay(image: image, screen: screen, mode: .region)
            action()
            // 覆盖层在按下时就关闭，不再补发 rightMouseUp。
            mouse(.rightMouseDown, 300, 300)
            let closed = app.keyWindow == nil
            if !closed { capture.cancelActiveCapture() }
            return closed
        }

        checkFocus("开始前")
        checkScreenFrame(screen, cancel: false)
        checkScreenFrame(screen, cancel: true)
        checkFocus("当前屏截图预览")
        capture.presentOverlay(image: image, screen: screen, mode: .region)
        checkFocus("区域截图")
        mouse(.leftMouseDown, 80, 120)
        mouse(.leftMouseDragged, 540, 360)
        mouse(.leftMouseUp, 540, 360)
        key("t", 17)
        mouse(.leftMouseDown, 120, 300)
        mouse(.leftMouseUp, 120, 300)
        guard let editor = app.keyWindow?.firstResponder as? NSTextView else { fatalError("文字工具没有获得键盘焦点") }
        editor.insertText("文字标注", replacementRange: NSRange(location: 0, length: 0))
        checkFocus("文字输入")
        editor.insertNewline(nil)
        key("f", 3)
        checkFocus("贴图后")
        precondition(pins.count == 1 && app.keyWindow == nil)
        pins.closeAll()

        // 右键固定取消整次截图：不随标注工具状态分层，框选前后行为一致。
        // 工具快捷键只在已有选区时生效，无选区时一律是移动模式。
        precondition(rightClickCancels {}, "尚未框选时右键没有取消截图")
        precondition(rightClickCancels {
            mouse(.leftMouseDown, 80, 120)
            mouse(.leftMouseDragged, 540, 360)
            mouse(.leftMouseUp, 540, 360)
        }, "已有选区、移动模式下右键没有取消截图")
        precondition(rightClickCancels {
            mouse(.leftMouseDown, 80, 120)
            mouse(.leftMouseDragged, 540, 360)
            mouse(.leftMouseUp, 540, 360)
            key("a", 0)
        }, "箭头工具激活时右键没有取消截图")

        capture.presentOverlay(image: image, screen: screen, mode: .region)
        checkFocus("再次截图")
        key(" ", 49)
        checkFocus("切换到窗口截图")
        precondition(app.keyWindow != nil && !(app.keyWindow?.contentView is CaptureOverlayView))
        key("\u{1b}", 53)
        checkFocus("取消后")
        precondition(app.keyWindow == nil)

        // Esc 保持分层：标注工具激活时只退出工具，不取消截图；再次 Esc 才取消。
        // 工具快捷键只在已有选区时生效，先框选再激活。
        capture.presentOverlay(image: image, screen: screen, mode: .region)
        mouse(.leftMouseDown, 80, 120)
        mouse(.leftMouseDragged, 540, 360)
        mouse(.leftMouseUp, 540, 360)
        key("r", 15)
        key("\u{1b}", 53)
        precondition(app.keyWindow != nil, "标注工具激活时 Esc 不应直接取消截图")
        key("\u{1b}", 53)
        precondition(app.keyWindow == nil, "移动模式下 Esc 应取消截图")
        checkFocus("Esc 分层取消后")

        // 同一轮事件中取消，不启动真实屏幕采集。
        capture.presentOverlay(image: image, screen: screen, mode: .scroll)
        checkFocus("滚动截图框选")
        mouse(.leftMouseDown, 80, 120)
        mouse(.leftMouseDragged, 540, 360)
        mouse(.leftMouseUp, 540, 360)
        let selection = CGRect(x: screen.frame.minX + 80, y: screen.frame.minY + 120, width: 460, height: 240)
        let windows = app.windows.filter { $0.isVisible && $0.level == .screenSaver }
        let border = windows.first { $0.frame == selection && $0.ignoresMouseEvents && !$0.canBecomeKey }
        let panel = windows.first { !$0.ignoresMouseEvents && !$0.canBecomeKey && !$0.frame.intersects(selection) } as? ScrollPreviewPanel
        if let panel, !hasReadableScrollHint(panel, image: image) {
            print("滚动失配后应显示清晰的恢复提示，并保留已拼好的预览")
            failed = true
        }
        capture.cancelActiveCapture()
        if border == nil || panel == nil || windows.contains(where: \.isVisible) {
            print("滚动截图需要穿透的固定框和独立操作面板，取消后都应消失")
            failed = true
        }
        if failed { exit(1) }
    }

    @MainActor private static func hasReadableScrollHint(_ panel: ScrollPreviewPanel, image: CGImage) -> Bool {
        let views = panel.contentView!.subviews
        let labels = views.compactMap { $0 as? NSTextField }
        let thumbnail = views.compactMap { $0 as? NSImageView }.first
        var sampling = ScrollCapture.Sampling()
        let start = ContinuousClock.now
        func send(_ update: ScrollStitcher.Update, after milliseconds: Int) {
            if let visible = sampling.receive(update, at: start + .milliseconds(milliseconds)) {
                panel.update(visible, preview: visible == .started ? image : nil)
            }
        }
        send(.started, after: 0)
        let normal = labels.map(\.stringValue)
        guard let accepted = thumbnail?.image else { return false }
        send(.unmatched, after: 100)
        guard labels.map(\.stringValue) == normal else { return false }
        send(.unchanged, after: 150)
        send(.unmatched, after: 500)
        guard labels.map(\.stringValue) == normal else { return false }
        // 滚动停下后可能没有新帧，提示要能独立到期，不能沿用上一次失配的时间。
        guard sampling.expire(at: start + .milliseconds(600)) == nil,
              let expired = sampling.expire(at: start + .milliseconds(800)) else { return false }
        panel.update(expired, preview: nil)
        guard thumbnail?.image === accepted,
              let hint = zip(labels, normal).first(where: { $0.0.stringValue != $0.1 })?.0 else { return false }
        // 浅色背景下，橙色标记不能代替对比度足够的正文。
        var contrast: CGFloat = 0
        NSAppearance(named: .aqua)!.performAsCurrentDrawingAppearance {
            let gray = NSColorSpace(cgColorSpace: CGColorSpace(name: CGColorSpace.linearGray)!)!
            guard let ink = hint.textColor?.usingColorSpace(gray) else { return }
            let luminance = 1 - ink.alphaComponent * (1 - ink.whiteComponent)
            contrast = 1.05 / (luminance + 0.05)
        }
        send(.unchanged, after: 900)
        guard contrast >= 4.5, labels.map(\.stringValue) == normal else { return false }
        panel.update(.prepended(height: image.height + 80), preview: image)
        send(.unchanged, after: 1000)
        return hint.stringValue == "继续向上滚动"
    }

    @MainActor private static func checkScreenFrame(_ screen: NSScreen, cancel: Bool) {
        let panel = CaptureOverlayWindow(frame: screen.frame)
        let foreground = NSWorkspace.shared.frontmostApplication
        var finished = false
        let preview = Task {
            do {
                try await panel.previewScreen()
                precondition(!cancel, "取消预览后不应继续抓屏")
            } catch is CancellationError where cancel {
            } catch {
                fatalError("取景框预览失败：\(error)")
            }
            finished = true
        }
        let deadline = Date().addingTimeInterval(1)
        while !panel.isVisible && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.005)) }
        precondition(panel.isVisible && (panel.contentView?.layer?.borderWidth ?? 0) > 0, "未显示取景框")
        precondition(panel.frame == screen.frame && panel.ignoresMouseEvents && !panel.isKeyWindow)
        precondition(NSWorkspace.shared.frontmostApplication == foreground)
        if cancel { preview.cancel() }
        while !finished && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.005)) }
        precondition(finished, "预览未结束")
        precondition(!panel.isVisible, "抓屏前或取消后必须移除取景框")
    }
}
