import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

extension CapturePreferences.ImageFormat {
    public var contentType: UTType {
        switch self {
        case .png: return .png
        case .jpeg: return .jpeg
        case .tiff: return .tiff
        }
    }

    public func encode(_ image: CGImage) -> Data? {
        let buffer = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(buffer, contentType.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return buffer as Data
    }

    public func save(_ data: Data, in directory: URL, stem: String) throws -> URL {
        var index = 1
        while true {
            let name = index == 1 ? stem : "\(stem)-\(index)"
            let url = directory.appendingPathComponent(name).appendingPathExtension(rawValue)
            do {
                // 创建文件时检查冲突，避免检查路径后、写入前有同名文件出现。
                try data.write(to: url, options: .withoutOverwriting)
                return url
            } catch let error as CocoaError where error.code == .fileWriteFileExists {
                index += 1
            }
        }
    }
}
