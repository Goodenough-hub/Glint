import CoreGraphics
import CoreMedia
import CoreVideo
import Foundation
import GlintCore
import ScreenCaptureKit

/// 由主线程持有。每次启动都使用独立会话，旧会话的异步回调不能影响下一次录制。
final class RegionRecorder {
    private var session: RecordingSession?

    func start(
        displayID: CGDirectDisplayID,
        sourceRect: CGRect,
        pixelSize: CGSize,
        gif: Bool,
        preferences: CapturePreferences,
        onStatus: @escaping (String) -> Void,
        onFinish: @escaping (Result<URL, Error>) -> Void
    ) {
        cancel()
        guard let format = RecordingFormat(pixelSize: pixelSize, gif: gif, preferences: preferences) else {
            onFinish(.failure(RecordingSetupError.invalidRegion))
            return
        }
        let next = RecordingSession(status: { [weak self] sender, text in
            guard self?.session === sender else { return }
            onStatus(text)
        }, finish: { [weak self] sender, result in
            guard let self, self.session === sender else {
                // 停止后文件仍可能在封装；若此时用户取消，不再把文件交给保存面板。
                if case let .success(url) = result {
                    DispatchQueue.global(qos: .utility).async { try? FileManager.default.removeItem(at: url) }
                }
                return
            }
            self.session = nil
            onFinish(result)
        })
        session = next
        next.start(displayID: displayID, sourceRect: sourceRect, format: format)
        onStatus("正在准备录制…")
    }

    func stop() {
        session?.end(.stop(ProcessInfo.processInfo.systemUptime))
    }

    func cancel() {
        session?.end(.cancel)
        session = nil
    }

    deinit { session?.end(.cancel) }
}

private enum RecordingSetupError: LocalizedError {
    case invalidRegion
    case missingDisplay
    case missingApplication
    case noFrame

    var errorDescription: String? {
        switch self {
        case .invalidRegion: return "录制区域无效或过小，请重新选择"
        case .missingDisplay: return "未找到录制区域所在的显示器"
        case .missingApplication: return "无法从录制画面中排除 Glint 窗口"
        case .noFrame: return "录制尚未开始，未生成文件"
        }
    }
}

private final class RecordingSession: NSObject, SCStreamOutput, SCStreamDelegate {
    enum End {
        case stop(TimeInterval)
        case cancel
        case failure(Error)
    }

    private let queue = DispatchQueue(label: "Glint.recording", qos: .userInitiated, autoreleaseFrequency: .workItem)
    private let status: (RecordingSession, String) -> Void
    private let finish: (RecordingSession, Result<URL, Error>) -> Void
    private var stream: SCStream?
    private var output: RecordingOutput?
    private var timer: DispatchSourceTimer?
    private var ended = false

    init(status: @escaping (RecordingSession, String) -> Void,
         finish: @escaping (RecordingSession, Result<URL, Error>) -> Void) {
        self.status = status
        self.finish = finish
    }

    func start(displayID: CGDirectDisplayID, sourceRect: CGRect, format: RecordingFormat) {
        Task { [weak self] in
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
                // 仅在后台初始化时同步进入采集队列，避免跨队列持有屏幕内容快照。
                try self?.queue.sync {
                    guard let self, !self.ended else { return }
                    try self.configure(content, displayID: displayID, rect: sourceRect, format: format)
                }
            } catch {
                self?.end(.failure(error))
            }
        }
    }

    private func configure(_ content: SCShareableContent, displayID: CGDirectDisplayID, rect: CGRect,
                           format: RecordingFormat) throws {
        guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
            throw RecordingSetupError.missingDisplay
        }
        guard !rect.isEmpty, CGRect(origin: .zero, size: display.frame.size).contains(rect) else {
            throw RecordingSetupError.invalidRegion
        }
        let pid = getpid()
        guard let app = content.applications.first(where: { $0.processID == pid })
            ?? content.windows.first(where: { $0.owningApplication?.processID == pid })?.owningApplication else {
            throw RecordingSetupError.missingApplication
        }
        let filter = SCContentFilter(display: display, excludingApplications: [app], exceptingWindows: [])
        let config = SCStreamConfiguration()
        config.sourceRect = rect
        config.width = format.width
        config.height = format.height
        config.minimumFrameInterval = CMTime(value: 1, timescale: format.framesPerSecond)
        config.queueDepth = 4
        config.showsCursor = true
        config.capturesAudio = false
        config.pixelFormat = format.gif ? kCVPixelFormatType_32BGRA : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        output = try RecordingOutput(format: format)
        let capture = SCStream(filter: filter, configuration: config, delegate: self)
        try capture.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        capture.startCapture { [self] error in
            queue.async { [self] in
                if let error {
                    try? capture.removeStreamOutput(self, type: .screen)
                    terminate(.failure(error))
                } else if ended {
                    // startCapture 期间已取消或停止，不能留下迟到的采集流。
                    stopCapture(capture)
                } else {
                    stream = capture
                }
            }
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard !ended, type == .screen, let output, sampleBuffer.isValid, sampleBuffer.imageBuffer != nil,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false)
                  as? [[SCStreamFrameInfo: Any]],
              let raw = attachments.first?[.status] as? Int,
              let status = SCFrameStatus(rawValue: raw), status == .complete || status == .started else { return }
        let now = ProcessInfo.processInfo.systemUptime
        do {
            try output.append(sampleBuffer, uptime: now)
            if timer == nil && output.hasFrames { startTimer(at: now, format: output.url.pathExtension.uppercased()) }
        } catch {
            terminate(.failure(error))
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        end(.failure(error))
    }

    private func startTimer(at start: TimeInterval, format: String) {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: .seconds(1))
        timer.setEventHandler { [weak self] in
            guard let self, !self.ended else { return }
            let elapsed = Int(ProcessInfo.processInfo.systemUptime - start)
            let time = String(format: "%02d:%02d", elapsed / 60, elapsed % 60)
            DispatchQueue.main.async { self.status(self, "正在录制 \(format)  \(time)") }
        }
        self.timer = timer
        timer.resume()
    }

    func end(_ reason: End) {
        queue.async { self.terminate(reason) }
    }

    private func terminate(_ reason: End) {
        guard !ended else { return }
        ended = true
        timer?.cancel()
        timer = nil
        if let stream { stopCapture(stream) }
        stream = nil
        let output = self.output
        self.output = nil
        switch reason {
        case .cancel:
            output?.cancel()
        case let .failure(error):
            output?.cancel()
            deliver(.failure(error))
        case let .stop(uptime):
            guard let output else { return deliver(.failure(RecordingSetupError.noFrame)) }
            DispatchQueue.main.async { self.status(self, "正在写入文件…") }
            output.finish(uptime: uptime) { [self] result in
                deliver(result.map { output.url })
            }
        }
    }

    private func stopCapture(_ capture: SCStream) {
        capture.stopCapture { [self] _ in
            try? capture.removeStreamOutput(self, type: .screen)
        }
    }

    private func deliver(_ result: Result<URL, Error>) {
        DispatchQueue.main.async { self.finish(self, result) }
    }
}
