import Foundation
import CoreGraphics

public enum TextLayout {
    public typealias Fragment = (text: String, box: CGRect)

    /// Vision 的框以左下角为原点。先从上到下分行，再在每行内从左到右排列。
    public static func readingOrder(_ fragments: [Fragment]) -> String {
        var ordered = fragments.compactMap { fragment -> Fragment? in
            let text = fragment.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : (text, fragment.box)
        }
        ordered.sort { $0.box.midY > $1.box.midY }

        var line: [Fragment] = []
        var result = ""
        func appendLine() {
            guard !line.isEmpty else { return }
            line.sort { $0.box.minX < $1.box.minX }
            if !result.isEmpty { result.append("\n") }
            result += line.lazy.map { $0.text }.joined(separator: " ")
            line.removeAll(keepingCapacity: true)
        }

        for fragment in ordered {
            if let anchor = line.first?.box {
                // 始终与行首框比较，避免相邻框的偏移累积，把下一行也并进来。
                let box = fragment.box
                let overlap = min(anchor.maxY, box.maxY) - max(anchor.minY, box.minY)
                if overlap < min(anchor.height, box.height) / 2 { appendLine() }
            }
            line.append(fragment)
        }
        appendLine()
        return result
    }
}
