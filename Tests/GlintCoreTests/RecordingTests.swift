import AVFoundation
import ImageIO
import Testing
@testable import GlintCore

@Suite struct RecordingTests {
    @Test func sizesFitTheLongEdgeWithoutUpscaling() throws {
        let video = try #require(RecordingFormat(pixelSize: CGSize(width: 3840, height: 2160), gif: false))
        #expect(video.width == 1920 && video.height == 1080)
        #expect(video.framesPerSecond == 30)
        let gif = try #require(RecordingFormat(pixelSize: CGSize(width: 1200, height: 1600), gif: true))
        #expect(gif.width == 720 && gif.height == 960)
        #expect(gif.framesPerSecond == 10)
        let small = try #require(RecordingFormat(pixelSize: CGSize(width: 501, height: 199), gif: false))
        #expect(small.width == 500 && small.height == 198)
        #expect(RecordingFormat(pixelSize: .zero, gif: false) == nil)
        #expect(RecordingFormat(pixelSize: CGSize(width: CGFloat.infinity, height: 100), gif: true) == nil)
        #expect(RecordingFormat(pixelSize: CGSize(width: 8000, height: 1), gif: false) == nil)
    }

    @Test func frameTimesUseCaptureTimestampsAndAccountForIdleTail() {
        var timeline = RecordingTimeline(timescale: 100)
        #expect(timeline.endTick(uptime: 4) == nil)
        let invalid = timeline.advance(pts: .nan, uptime: 4)
        #expect(invalid == nil)
        let first = timeline.advance(pts: 200, uptime: 5)
        #expect(first == 0)
        let duplicate = timeline.advance(pts: 200.001, uptime: 5.1)
        let reordered = timeline.advance(pts: 199, uptime: 5.2)
        #expect(duplicate == nil && reordered == nil)
        let second = timeline.advance(pts: 200.123, uptime: 5.3)
        let third = timeline.advance(pts: 202.378, uptime: 7.5)
        #expect(second == 12 && third == 238)
        #expect(timeline.endTick(uptime: 10.25) == 525)
        #expect((timeline.endTick(uptime: 7.37) ?? 0) > 238)
    }

    @Test func gifPreservesFrameDelaysAndColors() async throws {
        let format = try #require(RecordingFormat(pixelSize: testSize, gif: true))
        let output = try RecordingOutput(format: format)
        defer { try? FileManager.default.removeItem(at: output.url) }
        try output.append(sample(pts: 30, red: true), uptime: 7)
        try output.append(sample(pts: 30.15, red: false), uptime: 7.2)
        try await finish(output, uptime: 8)
        let source = try #require(CGImageSourceCreateWithURL(output.url as CFURL, nil))
        #expect(CGImageSourceGetCount(source) == 2)
        for (index, delay) in [0.15, 0.85].enumerated() {
            let properties = try #require(CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any])
            let gif = try #require(properties[kCGImagePropertyGIFDictionary] as? [CFString: Any])
            let seconds = try #require(gif[kCGImagePropertyGIFDelayTime] as? Double)
            #expect(abs(seconds - delay) < 0.001)
            let frame = try #require(CGImageSourceCreateImageAtIndex(source, index, nil))
            var rgba = [UInt8](repeating: 0, count: 4)
            try rgba.withUnsafeMutableBytes { bytes in
                let context = try #require(CGContext(data: bytes.baseAddress, width: 1, height: 1,
                    bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                context.draw(frame, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            }
            #expect(rgba[index == 0 ? 0 : 2] > 200)
        }
    }

    @Test func staticVideoIsSilentAndLastsUntilStop() async throws {
        let format = try #require(RecordingFormat(pixelSize: testSize, gif: false))
        let output = try RecordingOutput(format: format)
        defer { try? FileManager.default.removeItem(at: output.url) }
        try output.append(sample(pts: 42, red: true), uptime: 8)
        try await finish(output, uptime: 10.5)
        let asset = AVURLAsset(url: output.url)
        let duration = try await asset.load(.duration)
        let tracks = try await asset.load(.tracks)
        #expect(abs(duration.seconds - 2.5) < 0.04)
        #expect(tracks.map(\.mediaType) == [.video])
    }

    @Test func staticGIFSplitsDelaysLongerThanTheFormatAllows() async throws {
        let format = try #require(RecordingFormat(pixelSize: testSize, gif: true))
        let output = try RecordingOutput(format: format)
        defer { try? FileManager.default.removeItem(at: output.url) }
        try output.append(sample(pts: 21, red: true), uptime: 1)
        try await finish(output, uptime: 1401)
        let source = try #require(CGImageSourceCreateWithURL(output.url as CFURL, nil))
        let count = CGImageSourceGetCount(source)
        #expect(count == 3)
        var duration = 0.0
        for index in 0..<count {
            let properties = try #require(CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any])
            let gif = try #require(properties[kCGImagePropertyGIFDictionary] as? [CFString: Any])
            duration += try #require(gif[kCGImagePropertyGIFDelayTime] as? Double)
        }
        #expect(abs(duration - 1400) < 0.001)
    }

    @Test func stoppingBeforeTheFirstFrameFailsWithoutLeavingAFile() async throws {
        for gif in [false, true] {
            let format = try #require(RecordingFormat(pixelSize: testSize, gif: gif))
            let output = try RecordingOutput(format: format)
            do {
                try await finish(output, uptime: 3)
                Issue.record("没有画面时不应生成录制文件")
            } catch RecordingError.noFrames {
                #expect(!FileManager.default.fileExists(atPath: output.url.path))
            }
        }
    }

    @Test func cancellingDeletesBothKindsOfTemporaryFile() throws {
        for gif in [false, true] {
            let format = try #require(RecordingFormat(pixelSize: testSize, gif: gif))
            let output = try RecordingOutput(format: format)
            try output.append(sample(pts: 0, red: true), uptime: 0)
            try output.append(sample(pts: 1, red: false), uptime: 1)
            output.cancel()
            #expect(!FileManager.default.fileExists(atPath: output.url.path))
        }
    }

    private let testSize = CGSize(width: 128, height: 96)

    private func finish(_ output: RecordingOutput, uptime: Double) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            output.finish(uptime: uptime) { result in continuation.resume(with: result) }
        }
    }

    private func sample(pts: Double, red: Bool) throws -> CMSampleBuffer {
        let width = Int(testSize.width), height = Int(testSize.height)
        var pixelBuffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, nil, &pixelBuffer)
        try #require(status == kCVReturnSuccess)
        let pixels = try #require(pixelBuffer)
        CVPixelBufferLockBaseAddress(pixels, [])
        let base = try #require(CVPixelBufferGetBaseAddress(pixels))
        for y in 0..<height {
            let line = base.advanced(by: y * CVPixelBufferGetBytesPerRow(pixels))
            line.assumingMemoryBound(to: UInt32.self).initialize(repeating: red ? 0xffff0000 : 0xff0000ff, count: width)
        }
        CVPixelBufferUnlockBaseAddress(pixels, [])
        let description = try CMVideoFormatDescription(imageBuffer: pixels)
        let timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMTime(seconds: pts, preferredTimescale: 600), decodeTimeStamp: .invalid)
        return try CMSampleBuffer(imageBuffer: pixels, formatDescription: description, sampleTiming: timing)
    }
}
