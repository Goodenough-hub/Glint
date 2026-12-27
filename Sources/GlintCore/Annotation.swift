import AppKit

public enum AnnotationTool: String, CaseIterable {
    case move, rect, ellipse, arrow, pen, highlight, mosaic, text, erase
}

/// 坐标和线宽均为屏幕局部点，原点在左下角。文字的起点是文本框左上角。
public struct Annotation {
    let tool: AnnotationTool
    let start: CGPoint
    let color: NSColor
    let width: CGFloat
    private(set) var end: CGPoint
    private(set) var path: [CGPoint] = []
    public var text = ""

    public init(tool: AnnotationTool, start: CGPoint, color: NSColor, width: CGFloat) {
        self.tool = tool
        self.start = start
        self.end = start
        self.color = color
        self.width = width
        if tool == .pen || tool == .highlight { path.append(start) }
    }

    public mutating func extend(to point: CGPoint) {
        end = point
        if tool == .pen || tool == .highlight { path.append(point) }
    }

    var bounds: CGRect {
        CGRect(x: min(start.x, end.x), y: min(start.y, end.y),
               width: abs(end.x - start.x), height: abs(end.y - start.y))
    }
}

public struct AnnotationHistory {
    public private(set) var marks: [Annotation] = []
    public var canUndo: Bool { !past.isEmpty }
    public var canRedo: Bool { !future.isEmpty }

    // 只保存逆操作。擦除时记下原下标，撤销后图层顺序不变。
    private enum Edit {
        case insert(Annotation, at: Int)
        case remove(at: Int)
    }

    private var past: [Edit] = []
    private var future: [Edit] = []

    public init() {}

    public mutating func add(_ mark: Annotation) {
        switch mark.tool {
        case .move, .erase: return
        case .text: guard !mark.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        case .pen, .highlight: guard mark.path.contains(where: { $0 != mark.start }) else { return }
        case .arrow: guard mark.start != mark.end else { return }
        case .rect, .ellipse: guard !mark.bounds.isEmpty else { return }
        case .mosaic: guard mark.bounds.width >= 1, mark.bounds.height >= 1 else { return }
        }
        record(.insert(mark, at: marks.count))
    }

    public mutating func erase(at point: CGPoint) {
        guard let index = AnnotationRenderer.topmostIndex(at: point, in: marks) else { return }
        record(.remove(at: index))
    }

    public mutating func undo() {
        guard let edit = past.popLast() else { return }
        let inverse = apply(edit)
        future.append(inverse)
    }

    public mutating func redo() {
        guard let edit = future.popLast() else { return }
        let inverse = apply(edit)
        past.append(inverse)
    }

    private mutating func record(_ edit: Edit) {
        let inverse = apply(edit)
        past.append(inverse)
        future.removeAll()
    }

    private mutating func apply(_ edit: Edit) -> Edit {
        switch edit {
        case let .insert(mark, index):
            marks.insert(mark, at: index)
            return .remove(at: index)
        case let .remove(index):
            return .insert(marks.remove(at: index), at: index)
        }
    }
}
