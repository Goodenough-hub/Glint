import CoreGraphics
import Foundation
import OSLog

/// 每次只保留上一帧和已确定的前缀。调用方应在同一后台任务中依次传入各帧。
public final class ScrollStitcher {
    public enum Update: Equatable {
        case started
        case unchanged
        case unmatched
        case appended(height: Int)
        case prepended(height: Int)
        case limitReached
    }

    public enum Failure: LocalizedError, Equatable {
        case tooSmall, sizeChanged, tooLarge, imageFailed, noMovement

        public var errorDescription: String? {
            switch self {
            case .tooSmall: return "滚动选区至少需要 64 × 96 像素"
            case .sizeChanged: return "选区尺寸已改变，请重新开始滚动截图"
            case .tooLarge: return "滚动截图超过了尺寸上限，请缩小选区"
            case .imageFailed: return "无法生成滚动截图"
            case .noMovement: return "没有拼接到新内容，请在正文区域向上或向下滚动"
            }
        }
    }

    private let maxPixels: Int
    private let previewWidth: Int
    private let allowsUpward: Bool
    private var upward = false
    public private(set) var preview: CGImage?
    private var previous: Frame?
    private var prefix = NSMutableData()
    private var startRow = 0

    public init(maxPixels: Int = 32_000_000, previewWidth: Int = 0, allowsUpward: Bool = false) {
        self.previewWidth = previewWidth
        self.maxPixels = maxPixels
        self.allowsUpward = allowsUpward
    }

    public func append(_ image: CGImage) throws -> Update {
        try Self.validate(width: image.width, height: image.height, maxPixels: maxPixels)
        let frame = try Frame(width: image.width, height: image.height)
        frame.context.setBlendMode(.copy)
        frame.context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return try append(frame)
    }

    private static func validate(width: Int, height: Int, maxPixels: Int) throws {
        guard width >= 64, height >= 96 else { throw Failure.tooSmall }
        guard height <= 8192, height <= maxPixels / width else { throw Failure.tooLarge }
    }

    private func append(_ next: Frame) throws -> Update {
        let width = next.context.width, height = next.context.height
        guard let last = previous else {
            try Self.validate(width: width, height: height, maxPixels: maxPixels)
            previous = next
            updatePreview(total: height)
            return .started
        }
        guard width == last.context.width, height == last.context.height else { throw Failure.sizeChanged }
        let old = last.rows, new = next.rows
        guard let moving = Self.movingRows(old, new) else { return .unchanged }
        guard let delta = Self.displacement(from: last, to: next, in: moving) else { return .unmatched }
        // 在屏幕坐标下匹配正负位移。首个唯一解确定方向，回滚时保留最后的可靠基准。
        let growsUp = delta < 0
        guard (!growsUp || allowsUpward), prefix.length == 0 || growsUp == upward else {
            os_log(.debug, log: Self.diagnostics, "rejected=reverse shift=%ld", delta)
            return .unmatched
        }
        let shift = abs(delta)
        let body = growsUp ? (height - moving.upperBound)..<(height - moving.lowerBound) : moving
        guard startRow <= body.upperBound else { return .unmatched }

        let total = prefix.length / last.context.bytesPerRow + height - startRow + shift
        guard total <= min(32_000, maxPixels / width) else {
            if prefix.length == 0 { throw Failure.tooLarge }
            return .limitReached
        }
        upward = growsUp
        let seam = join(last, next, body: body, shift: shift)
        last.copyRows(startRow..<(seam + shift), upward: upward, to: prefix)
        startRow = seam
        previous = next
        updatePreview(total: total)
        os_log(.debug, log: Self.diagnostics, "accepted shift=%ld total=%ld", delta, total)
        return upward ? .prepended(height: total) : .appended(height: total)
    }

    public func finish() throws -> CGImage {
        guard let last = previous, prefix.length > 0 else { throw Failure.noMovement }
        let context = last.context
        last.copyRows(startRow..<context.height, upward: upward, to: prefix)
        if upward { restoreReadingOrder(bytesPerRow: context.bytesPerRow) }
        defer {
            previous = nil
            preview = nil
            prefix = NSMutableData()
            startRow = 0
            upward = false
        }
        guard let provider = CGDataProvider(data: prefix as CFData),
              let space = context.colorSpace,
              let image = CGImage(
                  width: context.width, height: prefix.length / context.bytesPerRow,
                  bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: context.bytesPerRow,
                  space: space, bitmapInfo: context.bitmapInfo, provider: provider,
                  decode: nil, shouldInterpolate: false, intent: .defaultIntent
              ) else { throw Failure.imageFailed }
        return image
    }

    // 向上滚动时按从下到上的顺序积累原图行，结束时只需一行临时空间原地调序。
    private func restoreReadingOrder(bytesPerRow: Int) {
        let temporary = UnsafeMutableRawPointer.allocate(byteCount: bytesPerRow, alignment: 4)
        defer { temporary.deallocate() }
        let rows = prefix.length / bytesPerRow
        for y in 0..<(rows / 2) {
            let a = prefix.mutableBytes.advanced(by: y * bytesPerRow)
            let b = prefix.mutableBytes.advanced(by: (rows - 1 - y) * bytesPerRow)
            temporary.copyMemory(from: a, byteCount: bytesPerRow)
            a.copyMemory(from: b, byteCount: bytesPerRow)
            b.copyMemory(from: temporary, byteCount: bytesPerRow)
        }
    }

    // 缩略图始终保持阅读顺序，只替换尚未确定的一端。
    private func updatePreview(total: Int) {
        guard previewWidth > 0, let source = previous?.context, let space = source.colorSpace,
              let image = source.makeImage() else { return }
        var width = min(preview?.width ?? previewWidth, image.width)
        // 超长时分档缩小，避免每一帧都重新采样已确认的内容。
        while width > 1 && total * width > 2048 * image.width { width /= 2 }
        let scale = CGFloat(width) / CGFloat(image.width)
        let height = max(1, Int((CGFloat(total) * scale).rounded()))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: space,
                                      bitmapInfo: source.bitmapInfo.rawValue) else { return }
        context.setBlendMode(.copy)
        context.setShouldAntialias(false)
        context.interpolationQuality = .medium
        if let preview {
            let oldHeight = (preview.height * width + preview.width / 2) / preview.width
            context.draw(preview, in: CGRect(x: 0, y: upward ? 0 : height - oldHeight, width: width, height: oldHeight))
            // 按全图绝对行号取整，小于一个缩略像素的多次滚动也能正确累积。
            let seam = Int((CGFloat(total - image.height + startRow) * scale).rounded())
            context.clip(to: CGRect(x: 0, y: upward ? seam : 0, width: width, height: height - seam))
        }
        let bottom = upward ? CGFloat(total - image.height) * scale : CGFloat(height) - CGFloat(total) * scale
        context.draw(image, in: CGRect(x: 0, y: bottom, width: CGFloat(width), height: CGFloat(image.height) * scale))
        preview = context.makeImage()
    }

    // 只在正文交集内选原图行，不回写已交付的前缀。两帧的悬停块可能分居接缝两侧。
    private func join(_ last: Frame, _ next: Frame, body: Range<Int>, shift: Int) -> Int {
        let lower = max(startRow - shift, body.lowerBound), upper = body.upperBound - shift
        let old = last.rows, new = next.rows
        // 接缝以滚动起点为第 0 行，仅在读取或修复像素时换回屏幕坐标。
        func screenRow(_ y: Int) -> Int { upward ? old.count - 1 - y : y }
        var seam = max(lower, body.lowerBound + (body.count - shift) / 2)
        var histogram = [Int](repeating: 0, count: 256)
        for y in body {
            if let level = old[screenRow(y)].background { histogram[level] += 1 }
        }
        // 照片等没有常见底色的区域仍取中点。
        guard let base = histogram.indices.max(by: { histogram[$0] < histogram[$1] }),
              histogram[base] >= body.count / 4 else { return seam }
        let stride = last.context.bytesPerRow
        var lastCleanCut = lower, blankRun = Changes()
        for y in lower..<upper {
            let source = screenRow(y + shift), target = screenRow(y)
            let a = old[source], b = new[target]
            let oldLevel = Int(base >= 128 ? a.levels.max() : a.levels.min())
            let newLevel = Int(base >= 128 ? b.levels.max() : b.levels.min())
            if y < seam, oldLevel == base, newLevel == base {
                let changed = a.different(from: b)
                if any(changed) {
                    // 新帧连续露出空白，可能是旧帧的悬停按钮消失了。
                    // 整段退到最近的相同行，避免切开图标或正在重绘的笔画。
                    if b.levels.min() == b.levels.max() {
                        blankRun.include(changed, at: y)
                    } else {
                        blankRun = Changes()
                    }
                    // 若上一次暂缓写入的首行仍在变化，继续让后帧补全它。
                    let crossesSeam = y + shift == startRow || y + 1 == seam
                    if crossesSeam || (blankRun.rowCount == 4 && blankRun.isLocal(maxHeight: 4)) {
                        seam = lastCleanCut
                    }
                    continue
                }
            }
            lastCleanCut = y + 1
            blankRun = Changes()
            if oldLevel == base && newLevel == base { continue }
            let oldTint = last.restored.contains(source) ? 0 : abs(oldLevel - base)
            let newTint = abs(newLevel - base)
            if oldTint > newTint {
                seam = min(seam, y)
            } else if oldTint < newTint && y >= seam {
                // 新帧在接缝下方又盖住另一行。只在结构一致时沿用旧图整行，绝不混色。
                let changed = a.different(from: b)
                guard !any(changed) || a.sameStructure(as: b, changed: changed) else { continue }
                next.context.data!.advanced(by: target * stride).copyMemory(
                    from: last.context.data!.advanced(by: source * stride), byteCount: stride)
                if oldTint == 0 { next.restored.insert(target) }
            }
        }
        return seam
    }

    // 判断是否滚动时看变化量；对齐后还要核对差异是否集中在同一处。
    private struct Changes {
        var top = Int.max, end = 0, rowCount = 0
        var columns = Row.Mask(repeating: false)
        var isEmpty: Bool { end == 0 }

        mutating func include(_ mask: Row.Mask, at y: Int) {
            guard any(mask) else { return }
            rowCount += 1
            top = min(top, y)
            end = y + 1
            columns = columns .| mask
        }

        func movingRange(in height: Int) -> Range<Int>? {
            guard end - top > height / 4 || Row.count(columns) > columns.scalarCount / 4 else { return nil }
            return top..<end
        }

        func isLocal(maxHeight: Int) -> Bool {
            guard end - top <= maxHeight else { return false }
            // 短重叠有时只剩一行，编号和日期分别错位时，变化列数虽少但相距很远。
            guard let left = columns.indices.first(where: { columns[$0] }),
                  let right = columns.indices.last(where: { columns[$0] }) else { return true }
            return right - left < columns.scalarCount / 4
        }
    }

    // 文字按整像素移动时，横线和圆角仍可能按分数像素重绘。
    private struct RowDifference {
        let changed: Row.Mask
        let blended: Row.Mask

        init(_ old: [Row], _ i: Int, _ new: [Row], _ y: Int) {
            let changed = old[i].different(from: new[y])
            self.changed = changed
            guard any(changed), i > 0, y > 0, i + 1 < old.count, y + 1 < new.count else {
                blended = .init(repeating: false)
                return
            }
            if old[i].sameStructure(as: new[y], changed: changed) {
                blended = changed
                return
            }
            // 两帧亮度沿同一方向过渡，且至少一帧有中间色。硬边移动一像素时只有两个端点色。
            let low = pointwiseMin(old[i].levels, new[y].levels)
            let high = pointwiseMax(old[i].levels, new[y].levels)
            let minAbove = pointwiseMin(old[i - 1].levels, new[y - 1].levels)
            let maxAbove = pointwiseMax(old[i - 1].levels, new[y - 1].levels)
            let minBelow = pointwiseMin(old[i + 1].levels, new[y + 1].levels)
            let maxBelow = pointwiseMax(old[i + 1].levels, new[y + 1].levels)
            // 同一底色在两帧里可能相差一个色阶。中间色必须超出这点舍入误差，
            // 例如 [237, 248, 255] 与 [236, 236, 255] 仍是同一条上升边。
            let riseError = pointwiseMax(maxAbove &- low, high &- minBelow)
            let fallError = pointwiseMax(maxBelow &- low, high &- minAbove)
            let rounding = pointwiseMax(.zero, pointwiseMin(riseError, fallError))
            let darkGap = low &- pointwiseMin(minAbove, minBelow)
            let lightGap = pointwiseMax(maxAbove, maxBelow) &- high
            let gradient = (rounding .<= 1) .& (pointwiseMax(darkGap, lightGap) .> rounding)

            // 单像素线在同色背景上分摊到相邻两行时，两行总亮度只差舍入误差。
            // 至少一帧的两行都要带色，排除整条线向上移动一像素的情况。
            let delta = old[i].levels &- new[y].levels
            func thinLine(_ step: Int) -> Row.Mask {
                let a = old[i + step].levels, b = new[y + step].levels
                let sum = delta &+ (a &- b)
                let balanced = (sum .>= -1) .& (sum .<= 1)
                guard any(balanced .& changed), old.indices.contains(i + 2 * step),
                      new.indices.contains(y + 2 * step) else { return .init(repeating: false) }
                let bg = old[i - step].levels
                let flat = (bg .== new[y - step].levels) .& (bg .== old[i + 2 * step].levels)
                    .& (bg .== new[y + 2 * step].levels)
                let shared = ((old[i].levels .!= bg) .& (a .!= bg)) .| ((new[y].levels .!= bg) .& (b .!= bg))
                return balanced .& flat .& shared
            }
            blended = changed .& (gradient .| thinLine(-1) .| thinLine(1))
        }

        var remaining: Row.Mask { changed .& .!blended }
    }

    // 找同一屏幕位置发生变化的范围。光标闪烁等小面积变化不移动基准帧。
    private static func movingRows(_ old: [Row], _ new: [Row]) -> Range<Int>? {
        var changes = Changes()
        for y in old.indices {
            changes.include(RowDifference(old, y, new, y).remaining, at: y)
        }
        guard let body = changes.movingRange(in: old.count) else { return nil }
        // 同时显示工具按钮和悬浮箭头时，变化范围可能跨半屏，正文仍完全静止。
        if changes.rowCount * 6 <= old.count,
           distributedSupport(old, new, shift: 0, rows: 1..<old.count) { return nil }
        return body
    }

    private enum Match { case aligned, partial }
    private static let diagnostics = OSLog(subsystem: "app.glint", category: "ScrollStitcher")

    // 三处边缘指向同一位移才核对重叠区。编号列错位时，重复的正文仍可能让大多数边缘吻合。
    // 优先选正文整体对齐的唯一位移；多个同样可信的解不能靠方向或重叠长度猜测。
    private static func displacement(from oldFrame: Frame, to newFrame: Frame, in body: Range<Int>) -> Int? {
        let old = oldFrame.rows, new = newFrame.rows
        let limit = min(old.count * 4 / 5, body.count - max(12, old.count / 10))
        guard limit > 0 else {
            os_log(.debug, log: diagnostics, "rejected=short body=%ld", body.count)
            return nil
        }
        var votes = [Int](repeating: 0, count: limit * 2 + 1)
        // 仅调试日志开启时统计拒绝前票数最高的两个位移。不记录画面或行特征。
        func reject(_ reason: String) -> Int? {
            guard diagnostics.isEnabled(type: .debug) else { return nil }
            var first = limit, second = limit
            for index in votes.indices where votes[index] > votes[second] {
                if votes[index] > votes[first] {
                    second = first
                    first = index
                } else {
                    second = index
                }
            }
            os_log(.debug, log: diagnostics,
                   "rejected=%{public}@ body=%ld shift=%ld votes=%ld alternate=%ld votes=%ld",
                   reason, body.count, first - limit, votes[first], second - limit, votes[second])
            if reason == "no-match", votes[first] >= 3 {
                let shift = first - limit
                let start = body.lowerBound + max(0, -shift) + 1
                let end = body.upperBound - max(0, shift)
                let stats = compare(old, new, shift: shift, rows: start..<end, step: 1)
                os_log(.debug, log: diagnostics,
                       "overlap=%ld errors=%ld/%ld raw=%ld/%ld changedRows=%ld",
                       end - start, stats.stable.errors, stats.stable.features,
                       stats.raw.errors, stats.raw.features, stats.changes.rowCount)
                logDiagnostics(old, new, shift: shift, rows: start..<end)
            }
            return nil
        }
        var aligned: Int?
        var partial = 0, partialCount = 0
        var nextProbe = body.lowerBound + 1
        for y in (body.lowerBound + 1)..<body.upperBound where y >= nextProbe {
            guard let x = new[y].edgeColumn(above: new[y - 1], excluding: old[y]) else { continue }
            nextProbe = y + max(1, body.count / 128)
            let a = new[y - 1].levels[x], b = new[y].levels[x]
            let first = max(body.lowerBound + 1, y - limit)
            let last = min(body.upperBound - 1, y + limit)
            for origin in first...last {
                guard abs(old[origin].levels[x] - b) <= 1,
                      abs(old[origin - 1].levels[x] - a) <= 1 else { continue }
                let shift = origin - y
                votes[limit + shift] += 1
                guard votes[limit + shift] == 3 else { continue }
                let allowPartial = aligned == nil && partialCount < 2
                switch match(old, new, shift: shift, in: body, allowPartial: allowPartial) {
                case .aligned:
                    guard aligned == nil else { return reject("ambiguous") }
                    aligned = shift
                case .partial:
                    partial = shift
                    partialCount += 1
                case nil: break
                }
            }
        }
        if let aligned { return aligned }
        // 浮层等变化可能跨过接缝。仅有一个候选时，保留原来的边缘容错。
        if partialCount == 1 { return partial }
        if partialCount == 0,
           let recovered = subpixelDisplacement(oldFrame, newFrame, votes: votes, limit: limit, in: body) {
            return recovered
        }
        return reject(partialCount == 0 ? "no-match" : "ambiguous")
    }

    private struct SubpixelCandidate {
        let shift: Int
        let space: String
        let cp: Double
        let cn: Double
        let phase: Double
        let consistentBands: Int
        let activeBands: Int
        let dx: Double
        let meanRes: Double
        let h1: Int
        let h3: Int
        let bad64: Int
        let active: Int
        let flatBad: Int
        let bands: Int
        let supporting: Int
        let conflicting: Int
        let maxColBands: Int
        let passed: Bool

        var errorRate: Double { meanRes }
    }

    private static let srgbToLinear: [Double] = (0...255).map { value in
        let c = Double(value) / 255.0
        return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }

    private static let linearToSRGB: [Double] = (0...4095).map { index in
        let c = Double(index) / 4095.0
        return (c <= 0.0031308 ? c * 12.92 : 1.055 * pow(c, 1.0 / 2.4) - 0.055) * 255.0
    }

    // 仅在整数像素匹配无候选时触发。Chromium/Electron 滚动会产生亚像素垂直重采样，
    // 直接在原始像素上拟合单一全局三点垂直核（sRGB 或线性光），并用同样的分块冲突规则验证唯一性。
    private static func subpixelDisplacement(
        _ oldFrame: Frame, _ newFrame: Frame, votes: [Int], limit: Int, in body: Range<Int>
    ) -> Int? {
        guard body.count >= 64, limit > 0 else { return nil }
        let candidates = subpixelCandidates(oldFrame.rows, newFrame.rows, votes: votes, limit: limit, in: body)
        guard !candidates.isEmpty else { return nil }

        var passing: [SubpixelCandidate] = []
        var bestRejected: SubpixelCandidate?
        var queue = candidates
        var tested = Set<Int>()
        var idx = 0
        while idx < queue.count, tested.count < 24 {
            let shift = queue[idx]
            idx += 1
            guard shift != 0, abs(shift) <= limit, tested.insert(shift).inserted else { continue }
            guard let chosen = evaluateSubpixelBidirectional(oldFrame, newFrame, shift: shift, in: body) else { continue }
            if chosen.passed {
                passing.append(chosen)
            } else {
                if bestRejected == nil || chosen.errorRate < bestRejected!.errorRate {
                    bestRejected = chosen
                }
                // 相位超过半像素时，补试相邻的最近整数位移（如 725/-0.66 -> 724，-691/+0.76 -> -690）。
                if abs(chosen.phase) > 0.50, chosen.consistentBands >= 4, chosen.h1 * 12 <= max(1, chosen.active) {
                    let sign = chosen.space.hasSuffix("-rev") ? -1 : 1
                    let neighbor = shift + sign * Int(chosen.phase.rounded())
                    if neighbor != 0, abs(neighbor) <= limit, !tested.contains(neighbor) {
                        queue.append(neighbor)
                    }
                }
            }
        }
        guard let best = passing.min(by: {
            if $0.meanRes != $1.meanRes { return $0.meanRes < $1.meanRes }
            if $0.flatBad != $1.flatBad { return $0.flatBad < $1.flatBad }
            return abs($0.shift) < abs($1.shift)
        }) else {
            if let r = bestRejected {
                os_log(.debug, log: diagnostics,
                       "subpx-rejected shift=%ld space=%{public}@ ph=%.2f cb=%ld/%ld dx=%.2f mr=%.2f h1=%ld h3=%ld b64=%ld fl=%ld act=%ld bands=%ld sup=%ld conf=%ld colMax=%ld",
                       r.shift, r.space, r.phase, r.consistentBands, r.activeBands, r.dx, r.meanRes,
                       r.h1, r.h3, r.bad64, r.flatBad, r.active, r.bands, r.supporting, r.conflicting, r.maxColBands)
                logSubpixelProfile(oldFrame, newFrame, shift: r.shift, cp: r.cp, cn: r.cn, linear: r.space.hasPrefix("lin"), reversed: r.space.hasSuffix("-rev"), in: body)
            } else if diagnostics.isEnabled(type: .debug) {
                var first = limit
                for index in votes.indices where votes[index] > votes[first] { first = index }
                if votes[first] >= 2, first != limit {
                    logSubpixelProfile(oldFrame, newFrame, shift: first - limit, cp: 0, cn: 0, linear: false, reversed: false, in: body)
                }
            }
            return nil
        }
        for other in passing where other.shift != best.shift {
            let adjacentHalf = abs(other.shift - best.shift) == 1
                && abs(best.phase) >= 0.35 && abs(other.phase) >= 0.35
            if !adjacentHalf {
                os_log(.debug, log: diagnostics, "subpx-ambiguous shift=%ld other=%ld", best.shift, other.shift)
                return nil
            }
        }
        os_log(.debug, log: diagnostics,
               "subpx-accepted shift=%ld space=%{public}@ ph=%.2f cb=%ld/%ld dx=%.2f mr=%.2f h1=%ld h3=%ld b64=%ld fl=%ld act=%ld bands=%ld sup=%ld conf=%ld",
               best.shift, best.space, best.phase, best.consistentBands, best.activeBands, best.dx, best.meanRes,
               best.h1, best.h3, best.bad64, best.flatBad, best.active, best.bands, best.supporting, best.conflicting)
        return best.shift
    }

    // 两帧都可能带亚像素相位，正向（old 模糊到 new 清晰）无法用平滑核反推时，改测反向（new 到 old）。
    private static func evaluateSubpixelBidirectional(
        _ oldFrame: Frame, _ newFrame: Frame, shift: Int, in body: Range<Int>
    ) -> SubpixelCandidate? {
        var best: SubpixelCandidate?
        for (source, target, delta, tag) in [
            (oldFrame, newFrame, shift, ""),
            (newFrame, oldFrame, -shift, "-rev"),
        ] {
            for linear in [false, true] {
                guard let candidate = evaluateSubpixel(
                    source, target, shift: delta, reportedShift: shift, in: body, linear: linear, suffix: tag
                ) else { continue }
                if candidate.passed { return candidate }
                if best == nil || candidate.errorRate < best!.errorRate { best = candidate }
                // 平坦区大面积失配（超过活跃边缘数的 50%）与重采样方向无关，可直接跳过后续核；
                // 单向 sRGB 平均残差已 > 25 时，无需再在同一方向尝试线性光核。
                if candidate.flatBad > 200 && candidate.flatBad * 2 > candidate.active { return best }
                if !linear && candidate.meanRes > 25.0 { break }
            }
        }
        return best
    }

    private static func subpixelCandidates(
        _ old: [Row], _ new: [Row], votes: [Int], limit: Int, in body: Range<Int>
    ) -> [Int] {
        var result: [Int] = []
        var seen = Set<Int>()
        func add(_ shift: Int) {
            guard shift != 0, abs(shift) <= limit, seen.insert(shift).inserted else { return }
            result.append(shift)
        }
        // 先纳入票数最高的两个候选（涵盖亚像素偏移下仍留有少量整数投票的情况）。
        var first = limit, second = limit
        for index in votes.indices where votes[index] > votes[second] {
            if votes[index] > votes[first] { second = first; first = index } else { second = index }
        }
        if votes[first] >= 2 { add(first - limit) }
        if votes[second] >= 2 { add(second - limit) }

        // 粗扫逐像素位移的一维纵向边缘均值，避免步长跳过奇数位移或 0.3–0.5px 时整数投票归零。
        let strideRows = max(2, body.count / 48)
        var probes: [Int] = []
        for y in stride(from: body.lowerBound + 1, to: body.upperBound - 1, by: strideRows) {
            let moved = old[y].different(from: new[y], tolerance: 2)
            let edge = new[y].different(from: new[y - 1], tolerance: 2)
                .| new[y + 1].different(from: new[y], tolerance: 2)
            if any(moved .& edge) { probes.append(y) }
        }
        guard !probes.isEmpty else { return result }
        var scored: [(shift: Int, score: Double)] = []
        scored.reserveCapacity(limit * 2)
        for shift in -limit...limit where shift != 0 {
            var sum = 0, count = 0
            for y in probes {
                let i = y + shift
                guard i >= body.lowerBound + 1, i < body.upperBound - 1 else { continue }
                let moved = old[i].different(from: new[i]) .| old[y].different(from: new[y])
                let edge = new[y].different(from: new[y - 1], tolerance: 2)
                    .| old[i].different(from: old[i - 1], tolerance: 2)
                let mask = moved .& edge
                guard any(mask) else { continue }
                for x in 0..<32 where mask[x] {
                    sum += abs(Int(new[y].levels[x]) - Int(old[i].levels[x]))
                    count += 1
                }
            }
            if count >= 24 {
                let score = Double(sum) / Double(count)
                if score < 48 { scored.append((shift, score)) }
            }
        }
        scored.sort { $0.score < $1.score }
        var peaks: [Int] = []
        for item in scored {
            if peaks.allSatisfy({ abs($0 - item.shift) >= 3 }) {
                peaks.append(item.shift)
                for offset in [-1, 0, 1] { add(item.shift + offset) }
                if peaks.count >= 4 { break }
            }
        }
        return Array(result.prefix(16))
    }

    private static func evaluateSubpixel(
        _ oldFrame: Frame, _ newFrame: Frame, shift: Int, reportedShift: Int,
        in body: Range<Int>, linear: Bool, suffix: String
    ) -> SubpixelCandidate? {
        let width = oldFrame.context.width, height = oldFrame.context.height
        let strideBytes = oldFrame.context.bytesPerRow
        guard let oldBase = oldFrame.context.data?.assumingMemoryBound(to: UInt8.self),
              let newBase = newFrame.context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        let start = body.lowerBound + max(0, -shift) + 1
        let end = body.upperBound - max(0, shift) - 1
        let overlap = end - start
        guard overlap >= max(48, height / 4) else { return nil }
        let xStart = max(1, width / 20)
        let xEnd = min(width - 1, width - xStart)
        guard xEnd - xStart >= 32 else { return nil }

        let fitYStep = max(2, overlap / 180)
        let fitXStep = max(2, (xEnd - xStart) / 160)
        let scoreYStep = max(2, overlap / 320)
        let scoreXStep = max(2, (xEnd - xStart) / 320)

        @inline(__always) func toValue(_ byte: UInt8) -> Double {
            linear ? srgbToLinear[Int(byte)] : Double(byte)
        }
        @inline(__always) func toByte(_ value: Double) -> Double {
            guard linear else { return value }
            let clamped = max(0, min(1, value))
            return linearToSRGB[Int((clamped * 4095.0).rounded())]
        }
        @inline(__always) func luma(_ base: UnsafePointer<UInt8>, _ y: Int, _ x: Int) -> Double {
            let p = y * strideBytes + x * 4
            return (toValue(base[p]) + toValue(base[p + 1]) + toValue(base[p + 2])) / 3.0
        }
        @inline(__always) func isMoved(_ i: Int, _ y: Int, _ x: Int) -> Bool {
            let pi = i * strideBytes + x * 4
            let py = y * strideBytes + x * 4
            return abs(Int(oldBase[pi]) - Int(newBase[pi])) > 2
                || abs(Int(oldBase[pi + 1]) - Int(newBase[pi + 1])) > 2
                || abs(Int(oldBase[pi + 2]) - Int(newBase[pi + 2])) > 2
                || abs(Int(oldBase[py]) - Int(newBase[py])) > 2
                || abs(Int(oldBase[py + 1]) - Int(newBase[py + 1])) > 2
                || abs(Int(oldBase[py + 2]) - Int(newBase[py + 2])) > 2
        }

        func solve(refine: (cp: Double, cn: Double)?) -> (cp: Double, cn: Double) {
            var a11 = 0.0, a12 = 0.0, a22 = 0.0, b1 = 0.0, b2 = 0.0
            let outlierTol = linear ? 0.16 : 36.0
            for y in stride(from: start, to: end, by: fitYStep) {
                let i = y + shift
                for x in stride(from: xStart, to: xEnd, by: fitXStep) {
                    guard isMoved(i, y, x) else { continue }
                    let o0 = luma(oldBase, i, x)
                    let om = luma(oldBase, i - 1, x)
                    let op = luma(oldBase, i + 1, x)
                    let nv = luma(newBase, y, x)
                    if let refine {
                        let pred = o0 + refine.cp * (om - o0) + refine.cn * (op - o0)
                        if abs(toByte(nv) - toByte(pred)) > 8.0 { continue }
                    } else if abs(nv - o0) > outlierTol {
                        continue
                    }
                    let d1 = om - o0, d2 = op - o0, r = nv - o0
                    a11 += d1 * d1; a12 += d1 * d2; a22 += d2 * d2
                    b1 += d1 * r; b2 += d2 * r
                }
            }
            var cp = 0.0, cn = 0.0
            let minDet = linear ? 1e-8 : 1e-4
            let det = a11 * a22 - a12 * a12
            if det > minDet {
                cp = (a22 * b1 - a12 * b2) / det
                cn = (a11 * b2 - a12 * b1) / det
            }
            if cp < 0 { cp = 0; cn = a22 > (linear ? 1e-9 : 1e-4) ? b2 / a22 : 0 }
            if cn < 0 { cn = 0; cp = a11 > (linear ? 1e-9 : 1e-4) ? b1 / a11 : 0 }
            cp = max(0, min(0.55, cp))
            cn = max(0, min(0.55, cn))
            let total = cp + cn
            if total > 0.65 {
                let factor = 0.65 / total
                cp *= factor
                cn *= factor
            }
            return (cp, cn)
        }

        let initial = solve(refine: nil)
        let kernel: (cp: Double, cn: Double) = initial.cp + initial.cn >= 0.01 ? solve(refine: initial) : (0.0, 0.0)

        // 结合 5 项正交证据验证亚像素对齐（适配 Skia/Chromium 任意 gamma 与 bicubic 重采样）：
        // 1. 8 个纵分区垂直相位一致且无明显水平位移；
        // 2. 3-tap 拟合后的平均边缘残差显著小于 ±1 整数位移；
        // 3. 绝大多数边缘像素落在 3×1 / 3×3 局部包络内，且无 >64 色阶的全局大残差；
        // 4. 非边缘（平坦区）差异与 >64 大残差仍走 8×8 单列反复冲突拦截（防跨节误拼）；
        // 5. 至少 5 个纵分区有足够支撑。
        var active = 0, bad64 = 0, flatBad = 0, h1 = 0, h3 = 0
        var sumRes = 0.0, sumM1 = 0.0, sumP1 = 0.0
        var numY = [Double](repeating: 0, count: 8), denY = [Double](repeating: 0, count: 8)
        var numX = 0.0, denX = 0.0
        var blockActive = [Int](repeating: 0, count: 64)
        var blockConflict = [Int](repeating: 0, count: 64)
        let spanX = xEnd - xStart
        for y in stride(from: start, to: end, by: scoreYStep) {
            let i = y + shift
            let band = min(7, (y - start) * 8 / overlap)
            for x in stride(from: xStart, to: xEnd, by: scoreXStep) {
                guard isMoved(i, y, x) else { continue }
                let pi = i * strideBytes + x * 4
                let pm = (i - 1) * strideBytes + x * 4
                let pp = (i + 1) * strideBytes + x * 4
                let pl = i * strideBytes + (x - 1) * 4
                let pr = i * strideBytes + (x + 1) * 4
                let py = y * strideBytes + x * 4
                let l0 = (Double(oldBase[pi]) + Double(oldBase[pi + 1]) + Double(oldBase[pi + 2])) / 3.0
                let lm = (Double(oldBase[pm]) + Double(oldBase[pm + 1]) + Double(oldBase[pm + 2])) / 3.0
                let lp = (Double(oldBase[pp]) + Double(oldBase[pp + 1]) + Double(oldBase[pp + 2])) / 3.0
                let ll = (Double(oldBase[pl]) + Double(oldBase[pl + 1]) + Double(oldBase[pl + 2])) / 3.0
                let lr = (Double(oldBase[pr]) + Double(oldBase[pr + 1]) + Double(oldBase[pr + 2])) / 3.0
                let ln = (Double(newBase[py]) + Double(newBase[py + 1]) + Double(newBase[py + 2])) / 3.0
                let dyGrad = (lp - lm) * 0.5
                let dxGrad = (lr - ll) * 0.5
                if abs(dyGrad) > 4.0 { numY[band] += dyGrad * (ln - l0); denY[band] += dyGrad * dyGrad }
                if abs(dxGrad) > 4.0 { numX += dxGrad * (ln - l0); denX += dxGrad * dxGrad }

                let isEdge = max(abs(l0 - lm), abs(lp - l0)) > 8.0
                    || max(abs(l0 - ll), abs(lr - l0)) > 8.0
                let col = min(7, (x - xStart) * 8 / spanX)
                let idx = band * 8 + col
                if !isEdge {
                    let flatErr = max(
                        abs(Int(newBase[py]) - Int(oldBase[pi])),
                        abs(Int(newBase[py + 1]) - Int(oldBase[pi + 1])),
                        abs(Int(newBase[py + 2]) - Int(oldBase[pi + 2]))
                    )
                    if flatErr > 8 {
                        flatBad += 1
                        blockConflict[idx] += 1
                    }
                    continue
                }
                active += 1
                blockActive[idx] += 1
                sumM1 += abs(ln - lm)
                sumP1 += abs(ln - lp)
                var maxR = 0.0, outside1 = false, outside3 = false
                for c in 0..<3 {
                    let v0 = toValue(oldBase[pi + c])
                    let pred = toByte(v0 + kernel.cp * (toValue(oldBase[pm + c]) - v0)
                        + kernel.cn * (toValue(oldBase[pp + c]) - v0))
                    let bc = Int(newBase[py + c])
                    let err = abs(Double(bc) - pred)
                    if err > maxR { maxR = err }
                    let lo1 = min(Int(oldBase[pm + c]), Int(oldBase[pi + c]), Int(oldBase[pp + c]))
                    let hi1 = max(Int(oldBase[pm + c]), Int(oldBase[pi + c]), Int(oldBase[pp + c]))
                    if bc < lo1 - 6 || bc > hi1 + 6 { outside1 = true }
                    var lo3 = lo1, hi3 = hi1
                    if bc < lo1 - 6 || bc > hi1 + 6 {
                        for dy in -1...1 {
                            let rowOff = (i + dy) * strideBytes
                            for dx in -1...1 {
                                let val = Int(oldBase[rowOff + (x + dx) * 4 + c])
                                if val < lo3 { lo3 = val }
                                if val > hi3 { hi3 = val }
                            }
                        }
                        if bc < lo3 - 6 || bc > hi3 + 6 { outside3 = true }
                    }
                }
                sumRes += maxR
                if maxR > 64.0 {
                    bad64 += 1
                    blockConflict[idx] += 1
                }
                if outside1 { h1 += 1 }
                if outside3 { h3 += 1 }
            }
        }
        let meanRes = active > 0 ? sumRes / Double(active) : 255.0
        let sadM1 = active > 0 ? sumM1 / Double(active) : 255.0
        let sadP1 = active > 0 ? sumP1 / Double(active) : 255.0
        let activePhaseBands = (0..<8).compactMap { denY[$0] >= 500.0 ? numY[$0] / denY[$0] : nil }
        let sortedPhases = activePhaseBands.sorted()
        let medianPhase = sortedPhases.isEmpty ? 0.0 : sortedPhases[sortedPhases.count / 2]
        let consistentBands = activePhaseBands.filter { abs($0 - medianPhase) <= 0.16 }.count
        let dxPhase = denX > 500.0 ? numX / denX : 0.0

        var bandMasks = [UInt8](repeating: 0, count: 8)
        var supportedBands = 0, supporting = 0, conflicting = 0
        for band in 0..<8 {
            var bandSupport = 0
            for col in 0..<8 {
                let idx = band * 8 + col
                let act = blockActive[idx], conf = blockConflict[idx]
                if conf >= 2 {
                    bandMasks[col] |= UInt8(1 << band)
                    conflicting += 1
                } else if act >= 4 {
                    bandSupport += 1
                }
            }
            if bandSupport >= 2 {
                supportedBands += 1
                supporting += bandSupport
            }
        }
        let maxColBands = bandMasks.map(\.nonzeroBitCount).max() ?? 0
        let requiredConsistent = min(5, activePhaseBands.count)
        let phaseOK = activePhaseBands.count >= 4
            && consistentBands >= requiredConsistent
            && consistentBands * 4 >= activePhaseBands.count * 3
            && abs(medianPhase) <= 0.55
            && abs(dxPhase) <= 0.15
        let passed = active >= 200
            && phaseOK
            && meanRes <= 7.0
            && meanRes < 0.65 * min(sadM1, sadP1)
            && h1 * 100 <= active * 6
            && h3 * 100 <= active * 3
            && bad64 * 50 <= active
            && flatBad * 4 <= active
            && supportedBands >= 5
            && supporting >= 16
            && conflicting * 3 <= supporting
            && maxColBands < 5
        return SubpixelCandidate(
            shift: reportedShift, space: (linear ? "lin" : "srgb") + suffix, cp: kernel.cp, cn: kernel.cn,
            phase: medianPhase, consistentBands: consistentBands, activeBands: activePhaseBands.count,
            dx: dxPhase, meanRes: meanRes, h1: h1, h3: h3, bad64: bad64, active: active, flatBad: flatBad,
            bands: supportedBands, supporting: supporting, conflicting: conflicting, maxColBands: maxColBands, passed: passed
        )
    }

    // 仅在调试日志开启时统计失败原因（不含像素/文字）：逐分区垂直相位、水平位移、3×1/3×3 包络外残差、亮度残差。
    private static func logSubpixelProfile(
        _ oldFrame: Frame, _ newFrame: Frame, shift reportedShift: Int,
        cp: Double, cn: Double, linear: Bool, reversed: Bool, in body: Range<Int>
    ) {
        guard diagnostics.isEnabled(type: .debug) else { return }
        let src = reversed ? newFrame : oldFrame
        let dst = reversed ? oldFrame : newFrame
        let shift = reversed ? -reportedShift : reportedShift
        let w = src.context.width, sBytes = src.context.bytesPerRow
        guard let a = src.context.data?.assumingMemoryBound(to: UInt8.self),
              let b = dst.context.data?.assumingMemoryBound(to: UInt8.self) else { return }
        let start = body.lowerBound + max(0, -shift) + 1
        let end = body.upperBound - max(0, shift) - 1
        let overlap = end - start
        let xStart = max(1, w / 20), xEnd = min(w - 1, w - xStart)
        guard overlap >= 16, xEnd - xStart >= 16 else { return }
        let yStep = max(2, overlap / 320), xStep = max(2, (xEnd - xStart) / 320)
        @inline(__always) func toV(_ byte: UInt8) -> Double { linear ? srgbToLinear[Int(byte)] : Double(byte) }
        @inline(__always) func toB(_ val: Double) -> Double {
            guard linear else { return val }
            return linearToSRGB[Int((max(0, min(1, val)) * 4095.0).rounded())]
        }
        @inline(__always) func luma(_ p: UnsafePointer<UInt8>, _ o: Int) -> Double {
            (Double(p[o]) + Double(p[o + 1]) + Double(p[o + 2])) / 3.0
        }
        var lumaBad = 0, outH1 = 0, outH3 = 0, r5 = 0, r17 = 0, r65 = 0, active = 0
        var bandBad = [Int](repeating: 0, count: 8)
        var colBad = [Int](repeating: 0, count: 8)
        var numY = [Double](repeating: 0, count: 8), denY = [Double](repeating: 0, count: 8)
        var numX = 0.0, denX = 0.0, maxYDiff = 0
        var sumA1 = 0.0, sumM1 = 0.0, sumP1 = 0.0, flatN = 0
        for y in stride(from: start, to: end, by: yStep) {
            let i = y + shift
            let band = min(7, (y - start) * 8 / overlap)
            for x in stride(from: xStart, to: xEnd, by: xStep) {
                let pi = i * sBytes + x * 4, py = y * sBytes + x * 4
                let moved = abs(Int(a[pi]) - Int(b[pi])) > 2 || abs(Int(a[pi+1]) - Int(b[pi+1])) > 2 || abs(Int(a[pi+2]) - Int(b[pi+2])) > 2
                    || abs(Int(a[py]) - Int(b[py])) > 2 || abs(Int(a[py+1]) - Int(b[py+1])) > 2 || abs(Int(a[py+2]) - Int(b[py+2])) > 2
                guard moved else { continue }
                let pm = (i - 1) * sBytes + x * 4, pp = (i + 1) * sBytes + x * 4
                let pl = i * sBytes + (x - 1) * 4, pr = i * sBytes + (x + 1) * 4
                let l0 = luma(a, pi), lm = luma(a, pm), lp = luma(a, pp), ln = luma(b, py)
                let edge = max(abs(l0 - lm), abs(lp - l0)) > 8 || abs(l0 - luma(a, pl)) > 8 || abs(luma(a, pr) - l0) > 8
                let dyGrad = (lp - lm) * 0.5
                let dxGrad = (luma(a, pr) - luma(a, pl)) * 0.5
                if abs(dyGrad) > 4 { numY[band] += dyGrad * (ln - l0); denY[band] += dyGrad * dyGrad }
                if abs(dxGrad) > 4 { numX += dxGrad * (ln - l0); denX += dxGrad * dxGrad }
                if !edge {
                    if abs(ln - l0) > 4 { flatN += 1 }
                    continue
                }
                active += 1
                var maxR = 0.0, outside1 = false, outside3 = false
                for c in 0..<3 {
                    let v0 = toV(a[pi + c])
                    let pred = toB(v0 + cp * (toV(a[pm + c]) - v0) + cn * (toV(a[pp + c]) - v0))
                    let bc = Int(b[py + c])
                    let err = abs(Double(bc) - pred)
                    if err > maxR { maxR = err }
                    let lo1 = min(Int(a[pm + c]), Int(a[pi + c]), Int(a[pp + c]))
                    let hi1 = max(Int(a[pm + c]), Int(a[pi + c]), Int(a[pp + c]))
                    if bc < lo1 - 4 || bc > hi1 + 4 { outside1 = true }
                    var lo3 = lo1, hi3 = hi1
                    for dy in -1...1 {
                        let rowOff = (i + dy) * sBytes
                        for dx in -1...1 {
                            let val = Int(a[rowOff + (x + dx) * 4 + c])
                            if val < lo3 { lo3 = val }
                            if val > hi3 { hi3 = val }
                        }
                    }
                    if bc < lo3 - 4 || bc > hi3 + 4 { outside3 = true }
                }
                let lumaPred = ((toB(toV(a[pi]) + cp * (toV(a[pm]) - toV(a[pi])) + cn * (toV(a[pp]) - toV(a[pi])))
                    + toB(toV(a[pi+1]) + cp * (toV(a[pm+1]) - toV(a[pi+1])) + cn * (toV(a[pp+1]) - toV(a[pi+1])))
                    + toB(toV(a[pi+2]) + cp * (toV(a[pm+2]) - toV(a[pi+2])) + cn * (toV(a[pp+2]) - toV(a[pi+2])))) / 3.0)
                if abs(ln - lumaPred) > 4 { lumaBad += 1 }
                sumA1 += abs(ln - l0); sumM1 += abs(ln - lm); sumP1 += abs(ln - lp)
                if maxR > 4 {
                    bandBad[band] += 1
                    colBad[min(7, (x - xStart) * 8 / (xEnd - xStart))] += 1
                    if maxR <= 16 { r5 += 1 } else if maxR <= 64 { r17 += 1 } else { r65 += 1 }
                    if Int(maxR) > maxYDiff { maxYDiff = Int(maxR) }
                }
                if outside1 { outH1 += 1 }
                if outside3 { outH3 += 1 }
            }
        }
        let phases = (0..<8).map { String(format: "%.2f", denY[$0] > 1 ? numY[$0] / denY[$0] : 0) }.joined(separator: ",")
        let dxPhase = denX > 1 ? numX / denX : 0
        let bb = bandBad.map(String.init).joined(separator: ",")
        let cb = colBad.map(String.init).joined(separator: ",")
        os_log(.debug, log: diagnostics,
               "subpx-prof shift=%ld act=%ld lBad=%ld flat=%ld h1=%ld h3=%ld r=%ld,%ld,%ld max=%ld dx=%.2f sad=%.1f/%.1f/%.1f",
               reportedShift, active, lumaBad, flatN, outH1, outH3, r5, r17, r65, maxYDiff, dxPhase,
               active > 0 ? sumM1 / Double(active) : 0,
               active > 0 ? sumA1 / Double(active) : 0,
               active > 0 ? sumP1 / Double(active) : 0)
        os_log(.debug, log: diagnostics,
               "subpx-dist shift=%ld phase=%{public}@ bb=%{public}@ cb=%{public}@",
               reportedShift, phases, bb, cb)
    }

    private struct Evidence {
        var features = 0, errors = 0, matchedRows = 0

        mutating func add(features count: Int, errors failed: Int) {
            features += count
            errors += failed
            if failed * 2 < count { matchedRows += 1 }
        }

        func sufficient(minRows: Int = 4) -> Bool {
            matchedRows >= minRows && features >= 16 && errors * 5 <= features
        }
    }

    private static func match(
        _ old: [Row], _ new: [Row], shift: Int, in body: Range<Int>, allowPartial: Bool
    ) -> Match? {
        let start = body.lowerBound + max(0, -shift)
        let end = body.upperBound - max(0, shift)
        let overlap = (start + 1)..<end
        // 等行距文本会产生大量候选。先抽样淘汰明显错位的，再逐行确认，不能凭抽样追加。
        let step = overlap.count / 48
        if step > 1 {
            let sample = compare(old, new, shift: shift, rows: overlap, step: step)
            if sample.stable.features >= 16 && sample.stable.errors * 2 > sample.stable.features { return nil }
            if !allowPartial && !sample.changes.isLocal(maxHeight: overlap.count / 4) { return nil }
        }
        let result = compare(old, new, shift: shift, rows: overlap, step: 1)
        // 短弹窗去掉高亮和阴影后可能只剩投票的三行。仅在逐行核验无残差时接受。
        let exact = result.changes.isEmpty && result.stable.errors == 0
        guard result.stable.sufficient(minRows: exact ? 3 : 4) else { return nil }
        if result.changes.isLocal(maxHeight: overlap.count / 4) { return .aligned }
        // 容许窄浮层、侧栏边界的少量残差。编号和日期跨列错位时，即使错误占比小也不能追加。
        guard allowPartial, result.raw.sufficient() else { return nil }
        let maxHeight = result.stable.errors * 40 <= result.stable.features ? overlap.count : overlap.count / 2
        if result.changes.isLocal(maxHeight: maxHeight) { return .partial }

        // 多个分散的按钮或一行重绘会拉大差异的外接框。
        // 只给长重叠且整体一致的候选补验，仍走 partial 的正反向唯一性检查。
        guard overlap.count >= old.count / 2, result.stable.errors * 12 <= result.stable.features,
              result.raw.errors * 8 <= result.raw.features,
              distributedSupport(old, new, shift: shift, rows: overlap) else { return nil }
        return .partial
    }

    // 只看确实移动过的位置，避免固定侧栏给错误的位移投票。
    private static func movingColumns(_ old: [Row], _ new: [Row], _ i: Int, _ y: Int) -> Row.Mask {
        old[i].different(from: new[i]) .| old[y].different(from: new[y])
    }

    private static func distributedSupport(
        _ old: [Row], _ new: [Row], shift: Int, rows: Range<Int>
    ) -> Bool {
        // 将 32 列合成 8 组，每 16 行检查一次。排除有残差的格子，
        // 空白、静止边栏及只剩少量相似分隔线的区域不能投票。
        let blockCount = (rows.count + 15) / 16
        var bands = 0, conflictingBlocks = 0, supportingBlocks = 0
        var conflictsByColumn = SIMD8<UInt8>.zero
        for block in 0..<blockCount {
            let start = rows.lowerBound + block * 16
            let end = min(start + 16, rows.upperBound)
            var conflict = Row.Mask(repeating: false)
            var hits = SIMD32<Int16>.zero
            for y in start..<end {
                let i = y + shift
                let moved = shift == 0 ? Row.Mask(repeating: true) : movingColumns(old, new, i, y)
                let diff = RowDifference(old, i, new, y)
                conflict = conflict .| (moved .& diff.remaining)
                let edge = new[y].different(from: new[y - 1], tolerance: 2)
                let aligned = .!(diff.changed .| old[i - 1].different(from: new[y - 1]))
                hits &+= SIMD32<Int16>.zero.replacing(with: 1, where: moved .& edge .& aligned)
            }
            let band = 1 << (block * 8 / blockCount)
            var supported = 0
            for x in stride(from: 0, to: 32, by: 4) {
                if conflict[x] || conflict[x + 1] || conflict[x + 2] || conflict[x + 3] {
                    // 同一列沿页面反复错位，更像不同条目的编号，不能按浮层忽略。
                    conflictsByColumn[x / 4] |= UInt8(band)
                    if conflictsByColumn[x / 4].nonzeroBitCount >= 5 {
                        if diagnostics.isEnabled(type: .debug) {
                            os_log(.debug, log: diagnostics, "repeated-conflict shift=%ld overlap=%ld col=%ld",
                                   shift, rows.count, x / 4)
                            logConflictProfile(old, new, shift: shift, rows: rows)
                        }
                        return false
                    }
                    conflictingBlocks += 1
                } else if hits[x] + hits[x + 1] + hits[x + 2] + hits[x + 3] >= 6 {
                    supported += 1
                }
            }
            if supported >= 2 {
                bands |= band
                supportingBlocks += supported
            }
        }
        // 至少五个纵向分区都有证据，且支持位移的块数至少为冲突块的三倍。
        os_log(.debug, log: diagnostics, "shift=%ld overlap=%ld bands=%ld support=%ld conflicts=%ld",
               shift, rows.count, bands.nonzeroBitCount, supportingBlocks, conflictingBlocks)
        return bands.nonzeroBitCount >= 5 && supportingBlocks >= 24 && conflictingBlocks * 3 <= supportingBlocks
    }

    // 仅在调试日志开启时统计纯数值分布，不记录像素、行特征或任何文字内容。
    private static func logDiagnostics(_ old: [Row], _ new: [Row], shift: Int, rows: Range<Int>) {
        guard rows.lowerBound < rows.upperBound else { return }
        var sameCount = 0, gradCount = 0, otherCount = 0
        var d2 = 0, d5 = 0, d17 = 0, d65 = 0
        var sumDelta = 0, totalChanged = 0
        var topSum = 0, topN = 0, botSum = 0, botN = 0
        let mid = rows.lowerBound + rows.count / 2
        for y in rows {
            let source = y + shift
            let moved = movingColumns(old, new, source, y)
            let diff = RowDifference(old, source, new, y)
            let active = moved .& (old[source].different(from: old[source - 1], tolerance: 2)
                .| new[y].different(from: new[y - 1], tolerance: 2))
            let hit = active .& diff.changed
            guard any(hit) else { continue }
            let structured = old[source].sameStructure(as: new[y], changed: diff.changed)
            for x in 0..<32 where hit[x] {
                let delta = Int(old[source].levels[x]) - Int(new[y].levels[x])
                let mag = abs(delta)
                sumDelta += delta
                totalChanged += 1
                if y < mid { topSum += delta; topN += 1 } else { botSum += delta; botN += 1 }
                if mag <= 4 { d2 += 1 } else if mag <= 16 { d5 += 1 } else if mag <= 64 { d17 += 1 } else { d65 += 1 }
                if structured { sameCount += 1 }
                else if diff.blended[x] { gradCount += 1 }
                else { otherCount += 1 }
            }
        }
        let mean = totalChanged > 0 ? Double(sumDelta) / Double(totalChanged) : 0
        let topMean = topN > 0 ? Double(topSum) / Double(topN) : 0
        let botMean = botN > 0 ? Double(botSum) / Double(botN) : 0
        os_log(.debug, log: diagnostics,
               "detail shift=%ld same=%ld grad=%ld other=%ld d2_4=%ld d5_16=%ld d17_64=%ld d65p=%ld mean=%.1f top=%.1f bot=%.1f",
               shift, sameCount, gradCount, otherCount, d2, d5, d17, d65, mean, topMean, botMean)
    }

    private static func logConflictProfile(_ old: [Row], _ new: [Row], shift: Int, rows: Range<Int>) {
        let blockCount = (rows.count + 15) / 16
        guard blockCount > 0 else { return }
        var bandMasks = [Int](repeating: 0, count: 8)
        var cells = [Int](repeating: 0, count: 8)
        var maxDiff = [Int](repeating: 0, count: 8)
        for block in 0..<blockCount {
            let start = rows.lowerBound + block * 16
            let end = min(start + 16, rows.upperBound)
            let band = 1 << (block * 8 / blockCount)
            for y in start..<end {
                let i = y + shift
                let moved = shift == 0 ? Row.Mask(repeating: true) : movingColumns(old, new, i, y)
                let rem = moved .& RowDifference(old, i, new, y).remaining
                for x in 0..<32 where rem[x] {
                    let g = x / 4
                    bandMasks[g] |= band
                    cells[g] += 1
                    let mag = abs(Int(old[i].levels[x]) - Int(new[y].levels[x]))
                    if mag > maxDiff[g] { maxDiff[g] = mag }
                }
            }
        }
        let bands = bandMasks.map { String($0.nonzeroBitCount) }.joined(separator: ",")
        let counts = cells.map { String($0) }.joined(separator: ",")
        let diffs = maxDiff.map { String($0) }.joined(separator: ",")
        os_log(.debug, log: diagnostics,
               "conflicts-profile shift=%ld bands=%{public}@ cells=%{public}@ maxDiff=%{public}@",
               shift, bands, counts, diffs)
    }

    private static func compare(
        _ old: [Row], _ new: [Row], shift: Int, rows: Range<Int>, step: Int
    ) -> (stable: Evidence, raw: Evidence, changes: Changes) {
        var stable = Evidence(), raw = Evidence(), changes = Changes()
        var previous: RowDifference?
        for y in stride(from: rows.lowerBound, to: rows.upperBound, by: step) {
            let source = y + shift
            let current = RowDifference(old, source, new, y)
            let above = previous ?? RowDifference(old, source - 1, new, y - 1)
            if step == 1 { previous = current }
            // 固定侧栏在原位置不变。重叠区首尾缺少一侧邻居，只参与边缘评分。
            let moved = movingColumns(old, new, source, y)
            if y + 1 < rows.upperBound {
                changes.include(moved .& current.remaining, at: y)
            }
            let edges = old[source].different(from: old[source - 1], tolerance: 2)
                .| new[y].different(from: new[y - 1], tolerance: 2)
            let active = moved .& edges
            let count = Row.count(active)
            if count == 0 { continue }
            let failed = Row.count(active .& (current.changed .| above.changed))
            raw.add(features: count, errors: failed)
            // 混色只出现在有差异的位置。同时扣除特征和错误，不能把它当作匹配成功的证据。
            let blended = Row.count(active .& (current.blended .| above.blended))
            stable.add(features: count - blended, errors: failed - blended)
        }
        return (stable, raw, changes)
    }

    // WindowServer 对同一内容重新合成时，个别通道可能相差一个色阶。
    // 比较各段平均亮度，允许舍入差；不改变实际写入长图的像素。
    private struct Row {
        private(set) var levels = SIMD32<Int16>.zero

        init(_ bytes: UnsafePointer<UInt8>, width: Int) {
            let margin = width / 20
            var start = margin
            for i in levels.indices {
                let end = margin + (width - 2 * margin) * (i + 1) / levels.scalarCount
                var sum = 0
                for x in start..<end {
                    sum += Int(bytes[x * 4]) + Int(bytes[x * 4 + 1]) + Int(bytes[x * 4 + 2])
                }
                levels[i] = Int16(sum / (3 * (end - start)))
                start = end
            }
        }

        typealias Mask = SIMDMask<SIMD32<Int16>>

        static func count(_ mask: Mask) -> Int {
            Int(SIMD32<Int16>.zero.replacing(with: 1, where: mask).wrappedSum())
        }

        func different(from other: Row, tolerance: Int16 = 1) -> Mask {
            let diff = levels &- other.levels
            return (diff .< -tolerance) .| (diff .> tolerance)
        }

        var background: Int? {
            let high = levels.max(), low = levels.min()
            if Self.count(levels .>= high - 1) >= 10 { return Int(high) }
            if Self.count(levels .<= low + 1) >= 10 { return Int(low) }
            return nil
        }

        // 半透明高亮和阴影会同时平移亮度、缩放对比度。归一化后每段都须吻合，
        // 且这些变化只从误差和特征中一起扣除，不给位移增加证据。
        func sameStructure(as other: Row, changed: Mask) -> Bool {
            // 高亮与阴影相遇时底色可能完全相同，此时只剩笔画变色。
            guard Self.count(changed) >= 4, !any(different(from: other, tolerance: 64)) else { return false }
            let low = levels.min(), otherLow = other.levels.min()
            let a = levels.max() - low, b = other.levels.max() - otherLow
            if max(a, b) <= 3 { return true }
            guard abs(a - b) <= max(a, b) / 3 + 2 else { return false }
            // 交叉相乘避免除法；255 × 255 超出 Int16。
            let left = SIMD32<Int32>(truncatingIfNeeded: levels &- low) &* Int32(b)
            let right = SIMD32<Int32>(truncatingIfNeeded: other.levels &- otherLow) &* Int32(a)
            let delta = left &- right, tolerance = 3 * Int32(max(a, b))
            return !any((delta .> tolerance) .| (delta .< -tolerance))
        }

        func edgeColumn(above: Row, excluding stationary: Row) -> Int? {
            var best: Int?, contrast: Int16 = 2
            for x in levels.indices where abs(levels[x] - stationary.levels[x]) > 1 {
                let delta = abs(levels[x] - above.levels[x])
                if delta > contrast {
                    best = x
                    contrast = delta
                }
            }
            return best
        }
    }

    private final class Frame {
        let context: CGContext
        // rows 始终记录采集时的特征。接缝只修改输出像素，记住已选到干净底色的行。
        var restored = IndexSet()

        // 回调只复制像素；跳过的帧不计算行特征，补接时也不重复计算。
        lazy var rows: [Row] = {
            let data = context.data!.assumingMemoryBound(to: UInt8.self)
            return (0..<context.height).map { y in
                Row(data.advanced(by: y * context.bytesPerRow), width: context.width)
            }
        }()

        init(width: Int, height: Int) throws {
            let bitmap = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(
                      data: nil, width: width, height: height, bitsPerComponent: 8,
                      bytesPerRow: width * 4, space: space, bitmapInfo: bitmap
                  ), context.data != nil else { throw Failure.imageFailed }
            self.context = context
        }

        func copyRows(_ range: Range<Int>, upward: Bool, to output: NSMutableData) {
            let stride = context.bytesPerRow
            let data = context.data!
            if !upward {
                output.append(data.advanced(by: range.lowerBound * stride), length: range.count * stride)
                return
            }
            let start = output.length
            output.increaseLength(by: range.count * stride)
            let destination = output.mutableBytes.advanced(by: start)
            for (index, y) in range.enumerated() {
                destination.advanced(by: index * stride).copyMemory(
                    from: data.advanced(by: (context.height - 1 - y) * stride), byteCount: stride)
            }
        }
    }

    /// 单个采集队列写入，单个拼接任务消费。锁只保护待处理帧，不跨越像素处理。
    public final class Buffer {
        private let lock = NSLock()
        private let byteLimit: Int
        // 首屏是待交付的基准，不参与后续历史帧的淘汰。
        private var initial: (id: Int, frame: Frame)?
        private var frames: [(id: Int, frame: Frame)] = []
        private var sequence = 0
        private var bytes = 0

        public init(byteLimit: Int = 96 * 1024 * 1024) {
            self.byteLimit = byteLimit
        }

        public func push(bgra: UnsafeRawBufferPointer, width: Int, height: Int, bytesPerRow: Int) throws {
            try ScrollStitcher.validate(width: width, height: height, maxPixels: 32_000_000)
            let stride = width * 4
            guard bytesPerRow >= stride, bgra.count / bytesPerRow >= height,
                  let source = bgra.baseAddress else { throw Failure.imageFailed }
            let frame = try Frame(width: width, height: height)
            let data = frame.context.data!
            if bytesPerRow == stride {
                data.copyMemory(from: source, byteCount: stride * height)
            } else {
                for y in 0..<height {
                    data.advanced(by: y * stride).copyMemory(from: source.advanced(by: y * bytesPerRow), byteCount: stride)
                }
            }
            lock.withLock {
                sequence += 1
                if sequence == 1 {
                    initial = (sequence, frame)
                    return
                }
                let size = stride * height
                // 单帧本身超过预算时只留最新一帧，不再留历史。
                while !frames.isEmpty && (frames.count >= 12 || bytes + size > byteLimit) { removeFirst() }
                frames.append((sequence, frame))
                bytes += size
            }
        }

        private func removeFirst() {
            let context = frames.removeFirst().frame.context
            bytes -= context.bytesPerRow * context.height
        }

        // 首屏按采集顺序建立基准。其后直达最新帧，失败才从尚未提交的帧里找桥。
        // 每次只返回一次真实进展；下一次重新对齐最新帧，期间到达的帧不被误删。
        public func next(for stitcher: ScrollStitcher) throws -> Update? {
            guard let target = lock.withLock({
                defer { initial = nil }
                return initial ?? frames.last
            }) else { return nil }
            let update = try stitcher.append(target.frame)
            if update == .unmatched {
                while let bridge = lock.withLock({ frames.first }), bridge.id < target.id {
                    try Task.checkCancellation()
                    let result = try stitcher.append(bridge.frame)
                    discard(through: bridge.id)
                    switch result {
                    case .appended, .prepended, .limitReached: return result
                    case .unchanged, .unmatched, .started: continue
                    }
                }
            }
            discard(through: target.id)
            return update
        }

        private func discard(through id: Int) {
            lock.withLock {
                while let first = frames.first, first.id <= id { removeFirst() }
            }
        }
    }
}
