import CoreGraphics
import Testing
@testable import GlintCore

@Suite struct TextLayoutTests {
    @Test func readsFromTopToBottomInVisionCoordinates() {
        let text = TextLayout.readingOrder([
            ("第三行", CGRect(x: 0.1, y: 0.1, width: 0.3, height: 0.1)),
            ("第一行", CGRect(x: 0.4, y: 0.8, width: 0.3, height: 0.1)),
            ("第二行", CGRect(x: 0.2, y: 0.5, width: 0.3, height: 0.1)),
        ])
        #expect(text == "第一行\n第二行\n第三行")
    }

    @Test func ordersMixedScriptsOnOneLineDespiteDifferentHeights() {
        let text = TextLayout.readingOrder([
            (" 繁體 ", CGRect(x: 0.7, y: 0.73, width: 0.2, height: 0.08)),
            ("Glint  2", CGRect(x: 0.4, y: 0.71, width: 0.2, height: 0.14)),
            ("简体", CGRect(x: 0.1, y: 0.7, width: 0.2, height: 0.1)),
        ])
        #expect(text == "简体 Glint  2 繁體")
    }

    @Test func slightOverlapDoesNotMergeAdjacentLines() {
        let text = TextLayout.readingOrder([
            ("下行", CGRect(x: 0.1, y: 0.41, width: 0.3, height: 0.1)),
            ("上行", CGRect(x: 0.1, y: 0.5, width: 0.3, height: 0.1)),
        ])
        #expect(text == "上行\n下行")
    }

    @Test func skipsBlankObservationsWithoutAddingLinesOrPlaceholderText() {
        let blank = (" \t\n　", CGRect(x: 0, y: 0.5, width: 1, height: 0.1))
        #expect(TextLayout.readingOrder([]).isEmpty)
        #expect(TextLayout.readingOrder([blank]).isEmpty)
        let text = TextLayout.readingOrder([
            blank,
            ("\n正文\n下一行\t", CGRect(x: 0, y: 0.1, width: 1, height: 0.2)),
        ])
        #expect(text == "正文\n下一行")
    }
}
