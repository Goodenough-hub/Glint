import AppKit
import SwiftUI
import GlintCore

final class CaptureOverlayView: NSView, NSTextFieldDelegate {
    var onSelection: ((CGRect, [Annotation], CapturePreferences.Destination?) -> Void)?
    var onCancel: (() -> Void)?
    var onPickWindow: (() -> Void)?
    private let image: CGImage
    private let pixelSize: CGSize
    private let mode: CaptureAction
    private let editable: Bool
    private let loupe: CaptureLoupe?
    private var selection = CGRect.zero
    private var drag: CaptureDrag?
    private var brush = CaptureBrush()
    private var history = AnnotationHistory()
    private var draft: Annotation?
    private var typing: NSTextField?
    private var spaceHeld = false
    private var finished = false
    private var toolbar: NSHostingView<CaptureToolbar>?
    private var palette: NSHostingView<CaptureToolbar>?
    private var busy: Bool { drag != nil || draft != nil && typing == nil }
    private var moving: Bool { spaceHeld || brush.tool == .move }
    private let blue = NSColor(hex: 0x167afa)

    init(image: CGImage, frame: CGRect, mode: CaptureAction, editable: Bool) {
        self.image = image
        self.mode = mode
        self.editable = mode == .region && editable
        pixelSize = CGSize(width: image.width, height: image.height)
        loupe = mode == .region ? CaptureLoupe(image: image, pointSize: frame.size) : nil
        super.init(frame: frame)
        wantsLayer = true
        if let loupe {
            loupe.isHidden = true
            addSubview(loupe)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
        if !selection.isEmpty {
            addCursorRect(selection, cursor: moving ? .openHand : brush.tool == .text ? .iBeam : .crosshair)
            for x in [selection.minX, selection.maxX] {
                addCursorRect(CGRect(x: x - 4, y: selection.minY, width: 8, height: selection.height), cursor: .resizeLeftRight)
            }
            for y in [selection.minY, selection.maxY] {
                addCursorRect(CGRect(x: selection.minX, y: y - 4, width: selection.width, height: 8), cursor: .resizeUpDown)
            }
        }
        for bar in visibleBars { addCursorRect(bar, cursor: .arrow) }
    }

    private var visibleBars: [CGRect] {
        [toolbar, palette].compactMap { view in
            guard let view, !view.isHidden else { return nil }
            return view.frame
        }
    }

    private func showLoupe(at point: CGPoint) {
        guard let loupe else { return }
        var obstacles = visibleBars
        guard bounds.contains(point), !obstacles.contains(where: { $0.contains(point) }) else {
            loupe.isHidden = true
            return
        }
        if !selection.isEmpty { obstacles.append(selection) }
        loupe.show(at: point, avoiding: obstacles)
    }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if typing != nil || busy || (!moving && selection.contains(point)) { loupe?.isHidden = true }
        else { showLoupe(at: point) }
    }

    override func mouseDown(with event: NSEvent) {
        guard !finished else { return }
        finishText()
        window?.makeFirstResponder(self)
        let point = convert(event.locationInWindow, from: nil)
        let gesture = CaptureDrag(start: point, selection: selection)
        loupe?.isHidden = true
        if gesture.kind == .move && !moving {
            if brush.tool == .erase {
                history.erase(at: point)
                refresh()
                return
            }
            draft = Annotation(tool: brush.tool, start: point, color: brush.color, width: brush.width)
            if brush.tool == .text {
                beginText(at: point)
                return
            }
        } else if gesture.kind == .move && event.clickCount == 2 {
            finish(.copy)
            return
        } else {
            drag = gesture
            if gesture.kind == .new { selection = .zero }
        }
        toolbar?.isHidden = true
        palette?.isHidden = true
        needsDisplay = true
    }

    /// 右键固定取消整次截图，不随标注工具状态分层，避免误触发工具切换。
    override func rightMouseDown(with event: NSEvent) {
        guard !finished else { return }
        onCancel?()
    }

    private func extendDraft(to point: CGPoint) {
        draft?.extend(to: CGPoint(x: min(max(point.x, selection.minX), selection.maxX),
                                  y: min(max(point.y, selection.minY), selection.maxY)))
    }

    override func mouseDragged(with event: NSEvent) {
        guard busy else { return }
        let point = convert(event.locationInWindow, from: nil)
        if let drag {
            selection = drag.rect(at: point, in: bounds)
            if drag.kind != .move { showLoupe(at: point) }
        } else {
            extendDraft(to: point)
        }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard busy else { return }
        let point = convert(event.locationInWindow, from: nil)
        if let drag {
            self.drag = nil
            selection = drag.committed(at: point, in: bounds)
            if drag.kind == .new && selection != drag.selection {
                brush.tool = .move
                history = AnnotationHistory()
            }
            if !editable && !selection.isEmpty { finish(nil); return }
        } else {
            extendDraft(to: point)
            if let draft { history.add(draft) }
            draft = nil
        }
        refresh()
    }

    private func beginText(at point: CGPoint) {
        let field = NSTextField(string: "")
        field.font = .systemFont(ofSize: 14 + brush.width * 2, weight: .semibold)
        field.textColor = brush.color
        field.backgroundColor = .white.withAlphaComponent(0.75)
        field.isBezeled = false
        field.focusRingType = .none
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.frame = CGRect(x: point.x - 2, y: point.y - field.intrinsicContentSize.height,
                             width: max(24, min(320, selection.maxX - point.x)), height: field.intrinsicContentSize.height)
        field.delegate = self
        typing = field
        addSubview(field)
        window?.makeFirstResponder(field)
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        let movement = notification.userInfo?["NSTextMovement"] as? Int
        finishText(discard: movement == NSTextMovement.cancel.rawValue)
    }

    private func finishText(discard: Bool = false) {
        guard let field = typing else { return }
        typing = nil
        field.delegate = nil
        if !discard, var mark = draft {
            mark.text = field.currentEditor()?.string ?? field.stringValue
            history.add(mark)
        }
        draft = nil
        field.removeFromSuperview()
        window?.makeFirstResponder(self)
        refresh()
    }

    /// Esc 分层出口：拖动中还原选区，标注工具激活时切回移动，否则取消截图。
    private func handleEscape() {
        if busy {
            if let drag { selection = drag.selection }
            drag = nil
            draft = nil
            refresh()
        } else if brush.tool != .move {
            perform(.tool(.move))
        } else { onCancel?() }
    }

    private func finish(_ destination: CapturePreferences.Destination?) {
        guard !finished, !busy, !selection.isEmpty else { return }
        finishText()
        finished = true
        onSelection?(selection, history.marks, destination)
    }

    private func perform(_ command: CaptureCommand) {
        guard !finished, !busy else { return }
        finishText()
        switch command {
        case let .tool(tool): brush.tool = brush.tool == tool ? .move : tool
        case let .color(index): brush.index = index
        case let .width(width): brush.width = width
        case .undo: history.undo()
        case .redo: history.redo()
        case .cancel: onCancel?(); return
        case let .finish(destination): finish(destination); return
        }
        refresh()
    }

    func handleKey(_ event: NSEvent) -> Bool {
        guard !finished else { return false }
        if event.type == .keyUp {
            guard event.keyCode == 49, spaceHeld else { return false }
            spaceHeld = false
            window?.invalidateCursorRects(for: self)
            return true
        }
        if let field = typing {
            if event.type == .keyDown && event.keyCode == 53 && !((field.currentEditor() as? NSTextView)?.hasMarkedText() ?? false) {
                finishText(discard: true)
                return true
            }
            return false
        }
        let flags = event.modifierFlags
        if event.type == .flagsChanged {
            if (event.keyCode == 56 || event.keyCode == 60), flags.contains(.shift),
               flags.intersection([.control, .command, .option]).isEmpty, loupe?.isHidden == false {
                loupe?.toggleFormat()
            }
            return false
        }
        if event.keyCode == 53 {
            handleEscape()
            return true
        }
        guard mode == .region, !busy, flags.intersection([.control, .option]).isEmpty else { return false }
        let key = event.charactersIgnoringModifiers?.uppercased()
        if flags.contains(.command) {
            guard !selection.isEmpty else { return false }
            switch key {
            case "Z": perform(flags.contains(.shift) ? .redo : .undo)
            case "S": finish(.save)
            case "C": finish(.copy)
            default: return false
            }
        } else if event.isARepeat {
            return true
        } else if event.keyCode == 49 {
            if selection.isEmpty { onPickWindow?() }
            else { spaceHeld = true; window?.invalidateCursorRects(for: self) }
        } else if key == "C", let loupe {
            if loupe.isHidden, let window { showLoupe(at: convert(window.mouseLocationOutsideOfEventStream, from: nil)) }
            if !loupe.isHidden, let value = loupe.reading {
                NSPasteboard.general.clearContents()
                if NSPasteboard.general.setString(value, forType: .string) { loupe.didCopy() }
            }
        } else if !selection.isEmpty, key == "F" {
            finish(.pin)
        } else if !selection.isEmpty, let tool = AnnotationTool.allCases.first(where: { $0.item.key == key }) {
            perform(.tool(tool))
        } else { return false }
        return true
    }

    private func refresh() {
        loupe?.isHidden = true
        needsDisplay = true
        defer { window?.invalidateCursorRects(for: self) }
        guard editable, !selection.isEmpty else {
            toolbar?.isHidden = true
            palette?.isHidden = true
            return
        }
        let bar = updateBar(toolbar, isPalette: false)
        toolbar = bar
        palette?.isHidden = true
        if brush.tool.usesInk { palette = updateBar(palette, isPalette: true) }
        let options = brush.tool.usesInk ? palette : nil
        let extra = options.map { $0.frame.height + 8 } ?? 0
        let h = bar.frame.height
        let below = selection.minY - 14 - h
        let above = selection.maxY + 34  // 给尺寸标签留出位置。
        let useTop = below < extra + 8 && above + h + extra <= bounds.height - 8
        let y = useTop ? above : max(8 + extra, below)
        func align(_ view: NSView, x: CGFloat, y: CGFloat) {
            view.setFrameOrigin(CGPoint(x: max(8, min(x, bounds.width - view.frame.width - 8)), y: y))
        }
        align(bar, x: selection.maxX - bar.frame.width, y: y)
        if let options {
            let index = AnnotationTool.allCases.firstIndex(of: brush.tool) ?? 0
            align(options, x: bar.frame.minX + CGFloat(index) * 37 - 48, y: useTop ? y + h + 8 : y - extra)
        }
    }

    private func updateBar(_ existing: NSHostingView<CaptureToolbar>?, isPalette: Bool) -> NSHostingView<CaptureToolbar> {
        let content = CaptureToolbar(brush: brush, canUndo: history.canUndo, canRedo: history.canRedo,
                                     palette: isPalette) { [weak self] in self?.perform($0) }
        if let existing {
            existing.rootView = content
            existing.isHidden = false
            return existing
        }
        let view = NSHostingView(rootView: content)
        view.sizingOptions = [.intrinsicContentSize]
        addSubview(view)
        view.setFrameSize(view.fittingSize)
        view.wantsLayer = true
        view.layer?.shadowColor = NSColor.black.cgColor
        view.layer?.shadowOpacity = 0.22
        view.layer?.shadowRadius = 10
        view.layer?.shadowOffset = CGSize(width: 0, height: -4)
        return view
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.draw(image, in: bounds)
        context.setFillColor(NSColor.black.withAlphaComponent(0.36).cgColor)
        context.addRect(bounds)
        if !selection.isEmpty { context.addRect(selection) }
        context.fillPath(using: .evenOdd)
        if selection.isEmpty {
            if drag == nil {
                drawHint(mode == .region ? "拖动框选  ·  空格切换窗口  ·  Esc / 右键取消" : "\(mode.title)  ·  拖动框选范围  ·  Esc / 右键取消")
            }
            return
        }
        if drag?.kind != .new {
            context.saveGState()
            context.clip(to: selection)
            AnnotationRenderer.draw(history.marks, draft: typing == nil ? draft : nil, in: context,
                                    source: image, pointSize: bounds.size)
            context.restoreGState()
        }
        context.setStrokeColor(blue.cgColor)
        context.stroke(selection, width: 2)
        if editable && !busy {
            context.setFillColor(NSColor.white.cgColor)
            context.setLineWidth(1.5)
            for x in [selection.minX, selection.midX, selection.maxX] {
                for y in [selection.minY, selection.midY, selection.maxY] where x != selection.midX || y != selection.midY {
                    let handle = CGRect(x: x - 3.5, y: y - 3.5, width: 7, height: 7)
                    context.fillEllipse(in: handle)
                    context.strokeEllipse(in: handle)
                }
            }
            if selection.minY > 62 && visibleBars.allSatisfy({ $0.minY > 62 }) {
                drawHint(brush.tool == .move ? "拖动移动选区  ·  双击复制  ·  C 取色  ·  F 贴图  ·  右键取消" : "\(brush.tool.item.title)  ·  按住空格移动选区  ·  Esc 退出工具  ·  右键取消")
            }
        }
        drawSizeLabel(for: selection)
    }

    private func drawHint(_ message: String) {
        let style: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: NSColor.white,
        ]
        let text = message as NSString
        let size = text.size(withAttributes: style)
        let box = CGRect(x: bounds.midX - size.width / 2, y: selection.isEmpty ? bounds.maxY - 82 : 26,
                         width: size.width, height: size.height)
        NSColor.black.withAlphaComponent(0.76).setFill()
        NSBezierPath(roundedRect: box.insetBy(dx: -16, dy: -9), xRadius: 10, yRadius: 10).fill()
        text.draw(in: box, withAttributes: style)
    }

    private func drawSizeLabel(for rect: CGRect) {
        guard let pixels = CaptureGeometry.pixelRect(selection: rect, pointSize: bounds.size, pixelSize: pixelSize) else { return }
        let text = "\(pixels.width) × \(pixels.height) px"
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
