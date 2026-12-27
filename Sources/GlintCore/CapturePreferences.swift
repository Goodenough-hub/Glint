import Foundation

public struct CapturePreferences: Codable, Equatable, Sendable {
    public enum Folder: String, Codable, CaseIterable, Sendable {
        case desktop, downloads, documents, ask

        public var directory: FileManager.SearchPathDirectory? {
            switch self {
            case .desktop: return .desktopDirectory
            case .downloads: return .downloadsDirectory
            case .documents: return .documentDirectory
            case .ask: return nil
            }
        }
    }

    public enum ImageFormat: String, Codable, CaseIterable, Sendable {
        case png, jpeg = "jpg", tiff
    }

    public enum Destination: Equatable, Sendable {
        case copy, save, pin, saveAs
    }

    public static let maxPins = 5

    public func destination(_ selection: Destination? = nil, pinCount: Int) -> Destination {
        let requested = selection ?? afterCapture.quickDestination
        return requested == .pin && pinCount >= Self.maxPins ? .saveAs : requested
    }

    public enum AfterCapture: String, Codable, CaseIterable, Sendable {
        case toolbar, copy, save, pin

        public var regionDestination: Destination? {
            switch self {
            case .toolbar: return nil
            case .copy: return .copy
            case .save: return .save
            case .pin: return .pin
            }
        }

        // 只有区域截图有操作栏，其他截图默认直接复制。
        public var quickDestination: Destination { regionDestination ?? .copy }
    }

    public enum Delay: Int, Codable, CaseIterable, Sendable {
        case three = 3, five = 5, ten = 10
    }

    public enum FrameRate: Int32, Codable, CaseIterable, Sendable {
        case fps15 = 15, fps24 = 24, fps30 = 30
    }

    public enum GIFQuality: String, Codable, CaseIterable, Sendable {
        case small, balanced, high

        var profile: (longEdge: CGFloat, fps: Int32) {
            switch self {
            case .small: return (720, 5)
            case .balanced: return (960, 10)
            case .high: return (1280, 15)
            }
        }
    }

    public enum Language: String, Codable, CaseIterable, Sendable {
        case simplifiedAndEnglish, simplified, traditional, english

        public var identifiers: [String] {
            switch self {
            case .simplifiedAndEnglish: return ["zh-Hans", "en-US"]
            case .simplified: return ["zh-Hans"]
            case .traditional: return ["zh-Hant"]
            case .english: return ["en-US"]
            }
        }
    }

    public var folder: Folder = .desktop
    public var imageFormat: ImageFormat = .png
    public var afterCapture: AfterCapture = .toolbar
    public var delay: Delay = .three
    public var frameRate: FrameRate = .fps30
    public var gifQuality: GIFQuality = .balanced
    public var language: Language = .simplifiedAndEnglish

    public init() {}
}
