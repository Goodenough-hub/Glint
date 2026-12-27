import Foundation

public struct RecordingFormat: Sendable {
    public let width: Int
    public let height: Int
    public let gif: Bool
    public let framesPerSecond: Int32
    var timescale: Int32 { gif ? 100 : 600 }

    public init?(pixelSize: CGSize, gif: Bool, preferences: CapturePreferences = CapturePreferences()) {
        guard pixelSize.width.isFinite, pixelSize.height.isFinite,
              pixelSize.width > 0, pixelSize.height > 0 else { return nil }
        let limit: CGFloat = gif ? preferences.gifQuality.profile.longEdge : 1920
        let scale = min(1, limit / max(pixelSize.width, pixelSize.height))
        // H.264 的 4:2:0 采样要求宽高为偶数。
        let alignment = gif ? 1 : 2
        let width = Int(pixelSize.width * scale) / alignment * alignment
        let height = Int(pixelSize.height * scale) / alignment * alignment
        guard min(width, height) >= (gif ? 1 : 16) else { return nil }
        self.width = width
        self.height = height
        self.gif = gif
        framesPerSecond = gif ? preferences.gifQuality.profile.fps : preferences.frameRate.rawValue
    }
}

struct RecordingTimeline {
    let timescale: Int32
    private var first: (pts: Double, uptime: Double)?
    private(set) var lastTick: Int64 = 0

    init(timescale: Int32) {
        self.timescale = timescale
    }

    // 先将每帧的绝对偏移量化，再相减，避免 GIF 的百分之一秒精度逐帧积累误差。
    mutating func advance(pts: Double, uptime: Double) -> Int64? {
        guard pts.isFinite, uptime.isFinite else { return nil }
        guard let first else {
            first = (pts, uptime)
            return 0
        }
        guard let tick = ticks(pts - first.pts), tick > lastTick else { return nil }
        lastTick = tick
        return tick
    }

    // 静止画面不会持续产生新帧，停止时间用单调时钟计算。
    func endTick(uptime: Double) -> Int64? {
        guard let first, let end = ticks(uptime - first.uptime) else { return nil }
        return max(lastTick + 1, end)
    }

    private func ticks(_ seconds: Double) -> Int64? {
        Int64(exactly: (seconds * Double(timescale)).rounded())
    }
}
