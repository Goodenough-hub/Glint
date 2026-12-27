import AppKit
import GlintCore
import SwiftUI

private let moduleRowHeight: CGFloat = 60
private let networkTileColor = Color.glint(light: 0x007F91, dark: 0x7FD5E1)

private final class ModuleDrag: ObservableObject {
    struct Move {
        let module: ModuleID
        let source: Int
        let target: Int
        let offset: CGFloat
    }

    @Published var move: Move?
}

struct ModuleRows: View {
    @ObservedObject var editor: LayoutEditor
    @StateObject private var drag = ModuleDrag()

    var body: some View {
        let order = editor.config.order
        let card = RoundedRectangle(cornerRadius: 13, style: .continuous)
        VStack(spacing: 0) {
            ForEach(order, id: \.self) { module in
                let moving = drag.move?.module == module
                ModuleRow(editor: editor, module: module, drag: drag)
                    .overlay(alignment: .bottom) {
                        if module != order.last && !moving {
                            Divider().padding(.leading, 44)
                        }
                    }
                    .background {
                        if moving {
                            card.fill(.background)
                                .shadow(color: .black.opacity(0.15), radius: 9, y: 4)
                                .overlay(card.strokeBorder(Theme.key))
                        }
                    }
                    .offset(y: moving ? drag.move?.offset ?? 0 : 0)
                    .zIndex(moving ? 1 : 0)
            }
        }
        .background(card.fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(card.strokeBorder(Color(nsColor: .separatorColor)))
        .overlay(alignment: .top) {
            if let move = drag.move, move.source != move.target {
                // 向下拖时，原行仍占位，插入线要画在目标行的下方。
                let boundary = move.target + (move.target > move.source ? 1 : 0)
                Capsule().fill(Theme.key)
                    .frame(height: 2)
                    .padding(.horizontal, 10)
                    .offset(y: CGFloat(boundary) * moduleRowHeight - 1)
                    .allowsHitTesting(false)
            }
        }
    }
}

private struct ModuleRow: View {
    @ObservedObject var editor: LayoutEditor
    let module: ModuleID
    let drag: ModuleDrag
    @HoverFlag private var hovering

    private var details: (symbol: String, description: String, color: Color) {
        switch module {
        case .shot: return ("camera.viewfinder", "截图、录屏与贴图", Theme.key)
        case .cpu: return ("cpu", "处理器使用率", Theme.usr)
        case .mem: return ("memorychip", "内存使用量", Theme.purple)
        case .ssd: return ("internaldrive", "监控卷存储空间", Theme.warn)
        case .net: return ("arrow.up.arrow.down", "实时上下行速率", networkTileColor)
        }
    }

    var body: some View {
        let visible = editor.config[module] != .panelOnly
        let info = details
        let color = visible ? info.color : Color.secondary
        HStack(spacing: 13) {
            SortHandle(module: module, editor: editor, drag: drag)
                .frame(width: 22, height: 42)
            SymbolIcon(name: info.symbol, size: 17, weight: .medium)
                .foregroundStyle(color)
                .frame(width: 34, height: 34)
                .background(color.opacity(0.11), in: RoundedRectangle(cornerRadius: 10))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(module.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(visible ? Color.primary : .secondary)
                Text(info.description)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if visible {
                Picker("\(module.title) 显示方式", selection: Binding(
                    get: { editor.config[module] },
                    set: { editor.setPlacement($0, for: module) }
                )) {
                    Text(Placement.combined.title).tag(Placement.combined)
                    Text(Placement.independent.title).tag(Placement.independent)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 112)
            } else {
                Text(Placement.panelOnly.title)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .padding(.trailing, 6)
            }
            Toggle("在菜单栏显示\(module.title)", isOn: Binding(
                get: { editor.config[module] != .panelOnly },
                set: { editor.setVisible($0, for: module) }
            ))
            .toggleStyle(.switch)
            .labelsHidden()
            .padding(.leading, 9)
        }
        .padding(.leading, 9)
        .padding(.trailing, 17)
        .frame(height: moduleRowHeight)
        .background(Theme.key.opacity(hovering ? 0.05 : 0), in: RoundedRectangle(cornerRadius: 11))
        .onHover { hovering = $0 }
    }
}

private struct SortHandle: NSViewRepresentable {
    let module: ModuleID
    let editor: LayoutEditor
    let drag: ModuleDrag

    func makeNSView(context: Context) -> Grip {
        Grip(self)
    }

    func updateNSView(_ view: Grip, context: Context) {
        view.handle = self
        view.setAccessibilityLabel("调整\(module.title)的位置")
        view.setAccessibilityValue(editor.config.order.firstIndex(of: module).map { $0 + 1 })
    }

    final class Grip: NSView {
        var handle: SortHandle
        private var startY: CGFloat?

        init(_ handle: SortHandle) {
            self.handle = handle
            super.init(frame: .zero)
            toolTip = "拖动排序，也可以按上下方向键"
            focusRingType = .exterior
            setAccessibilityElement(true)
            setAccessibilityRole(.incrementor)
        }

        required init?(coder: NSCoder) { return nil }

        override var acceptsFirstResponder: Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }
        override var focusRingMaskBounds: NSRect { bounds }

        override func drawFocusRingMask() {
            NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
        }

        override func resetCursorRects() {
            addCursorRect(bounds, cursor: .openHand)
        }

        override func draw(_ dirtyRect: NSRect) {
            NSColor.tertiaryLabelColor.setFill()
            for x in [-3.0, 3.0] {
                for y in [-5.5, 0, 5.5] {
                    NSBezierPath(ovalIn: NSRect(x: bounds.midX + x - 1.5, y: bounds.midY + y - 1.5,
                                                width: 3, height: 3)).fill()
                }
            }
        }

        override func mouseDown(with event: NSEvent) {
            window?.makeFirstResponder(self)
            startY = event.locationInWindow.y
        }

        override func mouseDragged(with event: NSEvent) {
            let order = handle.editor.config.order
            guard let startY, let source = order.firstIndex(of: handle.module) else { return }
            // 行随手柄移动，用窗口坐标计算位移，避免把行本身的偏移算进去。
            let offset = startY - event.locationInWindow.y
            let target = min(order.count - 1, max(0, source + Int((offset / moduleRowHeight).rounded())))
            if handle.drag.move?.target != target {
                handle.editor.previewMove(handle.module, to: target)
            }
            handle.drag.move = .init(module: handle.module, source: source, target: target, offset: offset)
        }

        override func mouseUp(with event: NSEvent) {
            guard startY != nil else { return }
            startY = nil
            guard let move = handle.drag.move else { return }
            handle.drag.move = nil
            handle.editor.move(move.module, to: move.target)
        }

        override func keyDown(with event: NSEvent) {
            if event.keyCode == 53, startY != nil {
                cancelDrag()
            } else if event.specialKey == .upArrow {
                shift(-1)
            } else if event.specialKey == .downArrow {
                shift(1)
            } else {
                super.keyDown(with: event)
            }
        }

        override func accessibilityPerformIncrement() -> Bool { shift(1) }
        override func accessibilityPerformDecrement() -> Bool { shift(-1) }

        @discardableResult private func shift(_ delta: Int) -> Bool {
            let order = handle.editor.config.order
            guard startY == nil, let source = order.firstIndex(of: handle.module),
                  order.indices.contains(source + delta) else { return false }
            handle.editor.move(handle.module, to: source + delta)
            return true
        }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow: newWindow)
            let center = NotificationCenter.default
            center.removeObserver(self, name: NSWindow.didResignKeyNotification, object: window)
            if let newWindow {
                center.addObserver(self, selector: #selector(windowResignedKey(_:)),
                                   name: NSWindow.didResignKeyNotification, object: newWindow)
            } else {
                cancelDrag()
            }
        }

        @objc private func windowResignedKey(_ notification: Notification) {
            cancelDrag()
        }

        override func resignFirstResponder() -> Bool {
            cancelDrag()
            return super.resignFirstResponder()
        }

        private func cancelDrag() {
            guard startY != nil else { return }
            startY = nil
            handle.drag.move = nil
            handle.editor.cancelMove()
        }
    }
}
