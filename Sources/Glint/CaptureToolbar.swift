import SwiftUI
import GlintCore

extension AnnotationTool {
    var item: (title: String, icon: String, key: String) {
        switch self {
        case .move: ("移动选区", "arrow.up.and.down.and.arrow.left.and.right", "V")
        case .rect: ("矩形", "rectangle", "R")
        case .ellipse: ("椭圆", "oval", "O")
        case .arrow: ("箭头", "arrow.up.right", "A")
        case .pen: ("画笔", "pencil.tip", "P")
        case .highlight: ("荧光笔", "highlighter", "H")
        case .mosaic: ("马赛克", "checkerboard.rectangle", "M")
        case .text: ("文字", "textformat", "T")
        case .erase: ("橡皮擦", "eraser", "E")
        }
    }

    var usesInk: Bool { self != .move && self != .mosaic && self != .erase }
}

struct CaptureBrush {
    static let colors: [(String, UInt32)] = [
        ("红色", 0xf04641), ("橙色", 0xff981e), ("黄色", 0xffda26), ("绿色", 0x10b883),
        ("蓝色", 0x167afa), ("紫色", 0xa16bfe), ("黑色", 0x202733), ("白色", 0xffffff),
    ]
    var tool: AnnotationTool = .move
    var width: CGFloat = 3
    private var ink = 0
    private var marker = 2
    var index: Int {
        get { tool == .highlight ? marker : ink }
        set { if tool == .highlight { marker = newValue } else { ink = newValue } }
    }
    var color: NSColor { NSColor(hex: Self.colors[index].1) }
}

enum CaptureCommand {
    case tool(AnnotationTool), color(Int), width(CGFloat), undo, redo, cancel
    case finish(CapturePreferences.Destination)
}

struct CaptureToolbar: View {
    let brush: CaptureBrush
    let canUndo: Bool
    let canRedo: Bool
    let palette: Bool
    let perform: (CaptureCommand) -> Void
    private let blue = Color(nsColor: NSColor(hex: 0x167afa))
    private let ink = Color(nsColor: NSColor(hex: 0x243447))

    var body: some View {
        HStack(spacing: 2) {
            if palette {
                swatches
            } else {
                ForEach(AnnotationTool.allCases, id: \.self) { tool in
                    if tool == .rect { divider }
                    let info = tool.item
                    button(info.icon, "\(info.title)  \(info.key)", .tool(tool), selected: brush.tool == tool)
                }
                divider
                button("arrow.uturn.backward", "撤销  ⌘Z", .undo).disabled(!canUndo).opacity(canUndo ? 1 : 0.3)
                button("arrow.uturn.forward", "重做  ⇧⌘Z", .redo).disabled(!canRedo).opacity(canRedo ? 1 : 0.3)
                divider
                button("xmark", "取消截图  Esc / 右键", .cancel)
                button("pin", "贴图  F", .finish(.pin))
                button("square.and.arrow.down", "保存  ⌘S", .finish(.save))
                button("doc.on.doc", "复制  ⌘C", .finish(.copy), primary: true)
            }
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: NSColor(hex: 0xfbfcfe))))
        .fixedSize()
        .environment(\.colorScheme, .light)
    }

    private var divider: some View {
        Rectangle().fill(ink.opacity(0.15)).frame(width: 1, height: 19).padding(.horizontal, 4)
    }

    private func button(_ icon: String, _ title: String, _ command: CaptureCommand,
                        selected: Bool = false, primary: Bool = false) -> some View {
        HoverButton(action: { perform(command) },
                    baseBackground: primary ? blue : selected ? blue.opacity(0.12) : .clear,
                    hoverBackground: primary ? blue.opacity(0.85) : blue.opacity(0.16)) {
            SymbolIcon(name: icon, size: 16, weight: .medium)
                .foregroundStyle(primary ? Color.white : selected ? blue : ink)
                .frame(width: primary ? 40 : 35, height: 34)
                .overlay(alignment: .topTrailing) {
                    if selected && brush.tool.usesInk {
                        Circle().fill(Color(nsColor: brush.color)).frame(width: 7, height: 7).padding(3)
                    }
                }
        }
        .accessibilityLabel(title).help(title)
    }

    private var swatches: some View {
        Group {
            ForEach(CaptureBrush.colors.indices, id: \.self) { index in
                let (name, value) = CaptureBrush.colors[index]
                HoverButton(action: { perform(.color(index)) }, hoverBackground: blue.opacity(0.1)) {
                    Circle().fill(Color(nsColor: NSColor(hex: value)))
                        .overlay(Circle().stroke(ink.opacity(0.15)))
                        .frame(width: 15, height: 15).padding(3)
                        .overlay(Circle().stroke(blue, lineWidth: brush.index == index ? 1.5 : 0))
                        .frame(width: 25, height: 27)
                }.accessibilityLabel(name).help(name)
            }
            divider
            ForEach([CGFloat(2), 3, 6], id: \.self) { width in
                let name = width == 2 ? "细" : width == 3 ? "中" : "粗"
                HoverButton(action: { perform(.width(width)) },
                            baseBackground: brush.width == width ? blue.opacity(0.13) : .clear,
                            hoverBackground: blue.opacity(0.18)) {
                    Circle().fill(ink).frame(width: width * 2, height: width * 2).frame(width: 25, height: 27)
                }.accessibilityLabel(name).help(name)
            }
        }
    }
}
