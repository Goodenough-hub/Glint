@preconcurrency import AVFoundation
import VideoToolbox

enum RecordingError: LocalizedError {
    case noFrames
    case encodingFailed

    var errorDescription: String? {
        switch self {
        case .noFrames: return "没有录到画面，请等待录制开始后再停止"
        case .encodingFailed: return "无法写入录制文件"
        }
    }
}

/// 在同一串行队列上使用，结束时二选一调用 finish 或 cancel。
public final class RecordingOutput {
    private enum Encoder {
        case video(AVAssetWriter, AVAssetWriterInput)
        case gif(AnimatedGIFWriter)
    }

    public let url: URL
    public var hasFrames: Bool { pending != nil }
    private let encoder: Encoder
    private var timeline: RecordingTimeline
    private var pending: CMSampleBuffer?

    public init(format: RecordingFormat) throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(format.gif ? "gif" : "mp4")
        self.url = url
        timeline = RecordingTimeline(timescale: format.timescale)
        do {
            if format.gif {
                encoder = .gif(try AnimatedGIFWriter(url: url, width: format.width, height: format.height))
            } else {
                let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
                let settings: [String: Any] = [
                    AVVideoCodecKey: AVVideoCodecType.h264,
                    AVVideoWidthKey: format.width,
                    AVVideoHeightKey: format.height,
                    AVVideoCompressionPropertiesKey: [
                        AVVideoExpectedSourceFrameRateKey: format.framesPerSecond,
                        AVVideoAllowFrameReorderingKey: false,
                    ] as [String: Any],
                ]
                let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
                input.expectsMediaDataInRealTime = true
                input.mediaTimeScale = format.timescale
                guard writer.canAdd(input) else { throw RecordingError.encodingFailed }
                writer.add(input)
                guard writer.startWriting() else { throw writer.error ?? RecordingError.encodingFailed }
                writer.startSession(atSourceTime: .zero)
                encoder = .video(writer, input)
            }
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }

    public func append(_ sample: CMSampleBuffer, uptime: Double) throws {
        if case let .video(writer, input) = encoder {
            guard writer.status == .writing else { throw writer.error ?? RecordingError.encodingFailed }
            if hasFrames && !input.isReadyForMoreMediaData { return }
        }
        let start = timeline.lastTick
        guard let end = timeline.advance(pts: sample.presentationTimeStamp.seconds, uptime: uptime) else { return }
        // 只保留最近一帧，等下一帧或停止信号到达后再确定它的实际时长。
        if let pending { try write(pending, from: start, to: end) }
        pending = sample
    }

    public func finish(uptime: Double, completion: @escaping (Result<Void, Error>) -> Void) {
        do {
            guard let pending, let end = timeline.endTick(uptime: uptime) else { throw RecordingError.noFrames }
            try write(pending, from: timeline.lastTick, to: end, final: true)
            self.pending = nil
            switch encoder {
            case let .gif(gif):
                try gif.finish()
                completion(.success(()))
            case let .video(writer, input):
                writer.endSession(atSourceTime: CMTime(value: end, timescale: timeline.timescale))
                input.markAsFinished()
                Task { [url] in
                    await writer.finishWriting()
                    guard writer.status == .completed else {
                        try? FileManager.default.removeItem(at: url)
                        completion(.failure(writer.error ?? RecordingError.encodingFailed))
                        return
                    }
                    completion(.success(()))
                }
            }
        } catch {
            cancel()
            completion(.failure(error))
        }
    }

    public func cancel() {
        pending = nil
        switch encoder {
        case let .video(writer, _):
            if writer.status == .writing { writer.cancelWriting() }
        case let .gif(gif): gif.cancel()
        }
        try? FileManager.default.removeItem(at: url)
    }

    private func write(_ sample: CMSampleBuffer, from start: Int64, to end: Int64, final: Bool = false) throws {
        switch encoder {
        case let .video(writer, input):
            guard writer.status == .writing else { throw writer.error ?? RecordingError.encodingFailed }
            let timing = CMSampleTimingInfo(
                duration: CMTime(value: end - start, timescale: timeline.timescale),
                presentationTimeStamp: CMTime(value: start, timescale: timeline.timescale),
                decodeTimeStamp: .invalid
            )
            let timed = try CMSampleBuffer(copying: sample, withNewTiming: [timing])
            guard input.append(timed) else { throw writer.error ?? RecordingError.encodingFailed }
        case let .gif(gif):
            var image: CGImage?
            guard let pixels = sample.imageBuffer,
                  VTCreateCGImageFromCVPixelBuffer(pixels, options: nil, imageOut: &image) == noErr,
                  let image else { throw RecordingError.encodingFailed }
            try gif.append(image, delay: end - start, onlyFrame: final && start == 0)
        }
    }
}
