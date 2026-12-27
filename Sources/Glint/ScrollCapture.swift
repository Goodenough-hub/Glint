import CoreGraphics
import Foundation
import GlintCore
import ScreenCaptureKit

final class ScrollCapture {
    private var task: Task<Void, Never>?
    private var hint: Task<Void, Never>?
    private var source: ScrollSource?
    private var sampling = Sampling()
    private var stopping = false

    deinit { cancel() }

    func start(
        displayID: CGDirectDisplayID, sourceRect: CGRect, pixelSize: CGSize,
        onUpdate: @escaping (ScrollStitcher.Update, CGImage?) -> Void,
        onFinish: @escaping (Result<CGImage, Error>) -> Void
    ) {
        guard task == nil else { return }
        stopping = false
        sampling = Sampling()
        let source = ScrollSource()
        self.source = source
        task = Task { @MainActor [weak self] in
            let result: Result<CGImage, Error>
            do {
                let image = try await Self.capture(
                    source: source, displayID: displayID, sourceRect: sourceRect, pixelSize: pixelSize
                ) { [weak self] update, preview in
                    guard let self, !Task.isCancelled, !self.stopping else { return }
                    if let visible = self.sampling.receive(update, at: .now) {
                        onUpdate(visible, preview)
                    }
                    if let deadline = self.sampling.deadline {
                        guard self.hint == nil else { return }
                        // 流在静止后可能不再出帧，不能依赖下一帧触发提示。
                        self.hint = Task { @MainActor [weak self] in
                            do { try await Task.sleep(until: deadline, clock: .continuous) } catch { return }
                            guard let self, !Task.isCancelled, !self.stopping else { return }
                            self.hint = nil
                            if let visible = self.sampling.expire(at: .now) { onUpdate(visible, nil) }
                        }
                    } else {
                        self.hint?.cancel()
                        self.hint = nil
                    }
                }
                result = .success(image)
            } catch {
                result = .failure(error)
            }
            guard let self, !Task.isCancelled else { return }
            self.hint?.cancel()
            self.hint = nil
            self.source = nil
            self.task = nil
            onFinish(result)
        }
    }

    func stop() {
        stopping = true
        hint?.cancel()
        hint = nil
        source?.end()
    }

    func cancel() {
        task?.cancel()
        task = nil
        stop()
        source = nil
    }

    private static func capture(
        source: ScrollSource, displayID: CGDirectDisplayID, sourceRect: CGRect, pixelSize: CGSize,
        report: @MainActor (ScrollStitcher.Update, CGImage?) -> Void
    ) async throws -> CGImage {
        try Task.checkCancellation()
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        try Task.checkCancellation()
        guard let display = content.displays.first(where: { $0.displayID == displayID }),
              let app = content.applications.first(where: { $0.processID == getpid() }) else {
            throw SourceError.unavailable
        }
        let filter = SCContentFilter(display: display, excludingApplications: [app], exceptingWindows: [])
        let config = SCStreamConfiguration()
        config.sourceRect = sourceRect
        config.width = Int(pixelSize.width.rounded())
        config.height = Int(pixelSize.height.rounded())
        config.showsCursor = false
        config.scalesToFit = false
        config.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        config.queueDepth = 4
        config.capturesAudio = false
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.colorSpaceName = CGColorSpace.sRGB

        guard !source.isEnded else { throw ScrollStitcher.Failure.noMovement }
        let stream = SCStream(filter: filter, configuration: config, delegate: source)
        try stream.addStreamOutput(source, type: .screen, sampleHandlerQueue: source.queue)
        defer { try? stream.removeStreamOutput(source, type: .screen) }
        try await stream.startCapture()

        let result: Result<CGImage, Error>
        do {
            result = .success(try await consume(source, report: report))
        } catch {
            result = .failure(error)
        }
        // 启动期间收到取消或完成也要等流停止，再移除输出、交付结果。
        source.end()
        try? await stream.stopCapture()
        return try result.get()
    }

    private static func consume(
        _ source: ScrollSource, report: @MainActor (ScrollStitcher.Update, CGImage?) -> Void
    ) async throws -> CGImage {
        let stitcher = ScrollStitcher(previewWidth: 360, allowsUpward: true)
        capture: for try await _ in source.changes.stream {
            while true {
                try Task.checkCancellation()
                guard let update = try autoreleasepool(invoking: { try source.frames.next(for: stitcher) }) else { break }
                await report(update, stitcher.preview)
                if update == .limitReached { break capture }
            }
        }
        try Task.checkCancellation()
        return try stitcher.finish()
    }

    struct Sampling {
        private(set) var deadline: ContinuousClock.Instant?
        private var lastReported: ScrollStitcher.Update?

        mutating func receive(_ update: ScrollStitcher.Update, at now: ContinuousClock.Instant) -> ScrollStitcher.Update? {
            if update == .unmatched {
                if deadline == nil && lastReported != .unmatched { deadline = now + .milliseconds(240) }
                return nil
            }
            deadline = nil
            guard update != lastReported else { return nil }
            lastReported = update
            return update
        }

        mutating func expire(at now: ContinuousClock.Instant) -> ScrollStitcher.Update? {
            guard let deadline, now >= deadline else { return nil }
            self.deadline = nil
            lastReported = .unmatched
            return .unmatched
        }
    }

    private enum SourceError: LocalizedError {
        case unavailable

        var errorDescription: String? { "无法获取滚动选区所在的屏幕或排除 Glint 窗口" }
    }
}

private final class ScrollSource: NSObject, SCStreamOutput, SCStreamDelegate {
    let queue = DispatchQueue(label: "Glint.ScrollSource", qos: .userInitiated)
    let frames = ScrollStitcher.Buffer()
    // 通知可合并，图像在有界缓存内，绝不把系统缓冲区交给异步任务。
    let changes = AsyncThrowingStream<Void, Error>.makeStream(bufferingPolicy: .bufferingNewest(1))
    private var ended = false
    var isEnded: Bool { queue.sync { ended } }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard !ended, type == .screen, sampleBuffer.isValid, let buffer = sampleBuffer.imageBuffer,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false)
                  as? [[SCStreamFrameInfo: Any]],
              let raw = attachments.first?[.status] as? Int,
              let status = SCFrameStatus(rawValue: raw), status == .complete || status == .started else { return }
        do {
            guard CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_32BGRA,
                  CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else {
                throw ScrollStitcher.Failure.imageFailed
            }
            defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
            guard let data = CVPixelBufferGetBaseAddress(buffer) else { throw ScrollStitcher.Failure.imageFailed }
            let bytes = UnsafeRawBufferPointer(start: data, count: CVPixelBufferGetDataSize(buffer))
            try frames.push(bgra: bytes, width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer),
                            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer))
            changes.continuation.yield(())
        } catch {
            finish(error)
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        queue.async { self.finish(error) }
    }

    func end() {
        queue.async { self.finish(nil) }
    }

    private func finish(_ error: Error?) {
        guard !ended else { return }
        ended = true
        changes.continuation.finish(throwing: error)
    }
}
