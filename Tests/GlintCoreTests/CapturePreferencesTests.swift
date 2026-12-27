import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import GlintCore

struct CapturePreferencesTests {
    @Test("默认仅区域截图显示操作栏；其余图片直接复制，其他策略适用于全部截图")
    func destinations() {
        var prefs = CapturePreferences()
        #expect(prefs.afterCapture.regionDestination == nil)
        #expect(prefs.afterCapture.quickDestination == .copy)

        let options: [(CapturePreferences.AfterCapture, CapturePreferences.Destination)] = [
            (.copy, .copy), (.save, .save), (.pin, .pin),
        ]
        for (option, destination) in options {
            prefs.afterCapture = option
            #expect(prefs.afterCapture.regionDestination == destination)
            #expect(prefs.afterCapture.quickDestination == destination)
        }
    }

    @Test("贴图位满时自动和手动贴图都改为询问另存，不影响复制和普通保存")
    func pinLimit() {
        var prefs = CapturePreferences()
        prefs.afterCapture = .pin
        #expect(prefs.destination(pinCount: 4) == .pin)
        #expect(prefs.destination(pinCount: 5) == .saveAs)
        #expect(prefs.destination(.copy, pinCount: 5) == .copy)
        #expect(prefs.destination(.save, pinCount: 5) == .save)
        prefs.afterCapture = .toolbar
        #expect(prefs.destination(.pin, pinCount: 5) == .saveAs)
    }

    @Test("非默认设置可持久化，目录和识别语言对应系统选项")
    func persistence() throws {
        var prefs = CapturePreferences()
        prefs.folder = .downloads
        prefs.imageFormat = .jpeg
        prefs.afterCapture = .save
        prefs.delay = .ten
        prefs.frameRate = .fps24
        prefs.gifQuality = .high
        prefs.language = .traditional
        let encoded = try JSONEncoder().encode(prefs)
        #expect(try JSONDecoder().decode(CapturePreferences.self, from: encoded) == prefs)
        #expect(CapturePreferences.Folder.allCases.map(\.directory) == [
            .desktopDirectory, .downloadsDirectory, .documentDirectory, nil,
        ])
        #expect(CapturePreferences.Language.allCases.map(\.identifiers) == [
            ["zh-Hans", "en-US"], ["zh-Hans"], ["zh-Hant"], ["en-US"],
        ])
    }

    @Test("延时选项决定实际倒计时秒数")
    @MainActor func countdown() async throws {
        for delay in CapturePreferences.Delay.allCases {
            var ticks: [Int] = []
            try await CaptureCountdown.run(seconds: delay.rawValue, tick: { ticks.append($0) }, wait: {})
            #expect(ticks == Array((1...delay.rawValue).reversed()))
        }
    }

    @Test("MP4 帧率与 GIF 档位独立，GIF 不放大选区")
    func recording() throws {
        var prefs = CapturePreferences()
        let size = CGSize(width: 2560, height: 1440)
        let profiles: [(CapturePreferences.GIFQuality, Int, Int32)] = [
            (.small, 720, 5), (.balanced, 960, 10), (.high, 1280, 15),
        ]
        for (quality, longEdge, fps) in profiles {
            prefs.gifQuality = quality
            for rate in CapturePreferences.FrameRate.allCases {
                prefs.frameRate = rate
                let video = try #require(RecordingFormat(pixelSize: size, gif: false, preferences: prefs))
                #expect(video.width == 1920 && video.framesPerSecond == rate.rawValue)
                let gif = try #require(RecordingFormat(pixelSize: size, gif: true, preferences: prefs))
                #expect(gif.width == longEdge && gif.framesPerSecond == fps)
            }
            let small = try #require(RecordingFormat(pixelSize: CGSize(width: 300, height: 200), gif: true, preferences: prefs))
            #expect(small.width == 300 && small.height == 200)
        }
    }

    @Test("自动保存的图片编码和扩展名匹配，同名文件不被覆盖")
    func imageFiles() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let context = try #require(CGContext(data: nil, width: 16, height: 8, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let image = try #require(context.makeImage())
        let formats: [(CapturePreferences.ImageFormat, UTType, String)] = [
            (.png, .png, "png"), (.jpeg, .jpeg, "jpg"), (.tiff, .tiff, "tiff"),
        ]
        for (format, contentType, suffix) in formats {
            let data = try #require(format.encode(image))
            let original = directory.appendingPathComponent("Glint-test.\(suffix)")
            try Data([42]).write(to: original)
            let first = try format.save(data, in: directory, stem: "Glint-test")
            let second = try format.save(data, in: directory, stem: "Glint-test")
            #expect(try Data(contentsOf: original) == Data([42]))
            #expect(first != second)
            #expect(first.pathExtension == suffix)
            let source = try #require(CGImageSourceCreateWithURL(first as CFURL, nil))
            #expect(CGImageSourceGetType(source) as String? == contentType.identifier)
            let decoded = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
            #expect(decoded.width == 16 && decoded.height == 8)
        }
    }
}
