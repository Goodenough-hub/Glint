import AppKit
import Testing
@testable import GlintCore

@Suite struct AnnotationHistoryTests {
    private func mark(_ tool: AnnotationTool, width: CGFloat = 2) -> Annotation {
        var mark = Annotation(tool: tool, start: CGPoint(x: 10, y: 10), color: .red, width: width)
        mark.extend(to: CGPoint(x: 90, y: 90))
        return mark
    }

    @Test func undoRedoRestoresErasedLayerAtItsOriginalIndex() {
        var history = AnnotationHistory()
        #expect(!history.canUndo)
        #expect(!history.canRedo)
        history.undo()
        history.redo()
        history.add(mark(.mosaic))
        history.add(mark(.pen))
        history.add(mark(.rect))

        // 矩形内部是空的；重叠的画笔和马赛克只擦掉上面的画笔。
        history.erase(at: CGPoint(x: 50, y: 50))
        #expect(history.marks.map(\.tool) == [.mosaic, .rect])
        history.undo()
        #expect(history.marks.map(\.tool) == [.mosaic, .pen, .rect])
        history.undo()
        #expect(history.marks.map(\.tool) == [.mosaic, .pen])
        history.redo()
        history.redo()
        #expect(history.marks.map(\.tool) == [.mosaic, .rect])
        #expect(!history.canRedo)
        history.erase(at: CGPoint(x: 50, y: 50))
        #expect(history.marks.map(\.tool) == [.rect])
    }

    @Test func missPreservesRedoButNewEditsDiscardIt() {
        var history = AnnotationHistory()
        history.add(mark(.ellipse))
        history.add(mark(.arrow))
        history.undo()
        history.erase(at: CGPoint(x: 50, y: 50))
        history.erase(at: CGPoint(x: 11, y: 11))
        #expect(history.canRedo)
        #expect(history.marks.map(\.tool) == [.ellipse])
        history.erase(at: CGPoint(x: 10, y: 50))
        #expect(history.marks.isEmpty)
        #expect(!history.canRedo)
        history.undo()
        history.add(mark(.rect))
        history.redo()
        #expect(history.marks.map(\.tool) == [.ellipse, .rect])
        history.undo()
        history.undo()
        #expect(!history.canUndo)
    }

    @Test("工具误点不产生空标注，也不清空重做记录")
    func emptyMark() {
        var history = AnnotationHistory()
        history.add(mark(.rect))
        history.undo()
        for tool in AnnotationTool.allCases {
            var point = Annotation(tool: tool, start: .zero, color: .red, width: 2)
            point.extend(to: .zero)
            history.add(point)
        }
        var line = Annotation(tool: .mosaic, start: .zero, color: .black, width: 2)
        for height: CGFloat in [0, 0.5] {
            line.extend(to: CGPoint(x: 20, y: height))
            history.add(line)
        }
        #expect(history.canRedo)
        history.redo()
        #expect(history.marks.map(\.tool) == [.rect])
        var loop = mark(.pen)
        loop.extend(to: CGPoint(x: 10, y: 10))
        history.add(loop)
        #expect(history.marks.map(\.tool) == [.rect, .pen])
    }

    @Test func eraserUsesBrushSegmentsAndHighlightThickness() {
        var history = AnnotationHistory()
        for tool in [AnnotationTool.pen, .highlight] {
            var line = Annotation(tool: tool, start: CGPoint(x: 10, y: 10), color: .blue, width: 4)
            line.extend(to: CGPoint(x: 10, y: 90))
            line.extend(to: CGPoint(x: 90, y: 90))
            history.add(line)
        }
        history.erase(at: CGPoint(x: 50, y: 50))
        #expect(history.marks.count == 2)
        history.erase(at: CGPoint(x: 19, y: 50))
        #expect(history.marks.map(\.tool) == [.pen])
        history.erase(at: CGPoint(x: 50, y: 90))
        #expect(history.marks.isEmpty)
    }

    @Test func eraserHitsArrowHeadAndTextInk() {
        var history = AnnotationHistory()
        var arrow = Annotation(tool: .arrow, start: CGPoint(x: 0, y: 20), color: .red, width: 8)
        arrow.extend(to: CGPoint(x: 100, y: 20))
        history.add(arrow)
        history.erase(at: CGPoint(x: 60, y: 35))
        #expect(history.marks.isEmpty)

        var text = Annotation(tool: .text, start: CGPoint(x: 20, y: 60), color: .black, width: 4)
        text.text = "H           H"
        history.add(text)
        history.erase(at: CGPoint(x: 55, y: 48))
        #expect(history.marks.count == 1)
        history.erase(at: CGPoint(x: 24, y: 48))
        #expect(history.marks.isEmpty)
    }
}
