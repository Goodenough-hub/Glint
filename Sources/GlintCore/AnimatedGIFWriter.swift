import Foundation
import ImageIO
import UniformTypeIdentifiers

/// ImageIO 创建多帧目标时需要预先知道帧数。录制时逐帧用它编码，把调色板和压缩数据直接写入 GIF89a。
final class AnimatedGIFWriter {
    private let file: FileHandle

    init(url: URL, width: Int, height: Int) throws {
        var header = Data("GIF89a".utf8)
        header.append(contentsOf: [UInt8(width & 255), UInt8(width >> 8), UInt8(height & 255), UInt8(height >> 8)])
        header.append(contentsOf: [0x70, 0, 0, 0x21, 0xff, 11])
        header.append(contentsOf: "NETSCAPE2.0".utf8)
        header.append(contentsOf: [3, 1, 0, 0, 0]) // 无限循环
        try header.write(to: url, options: .withoutOverwriting)
        file = try FileHandle(forWritingTo: url)
        try file.seekToEnd()
    }

    func append(_ image: CGImage, delay: Int64, onlyFrame: Bool) throws {
        let buffer = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(buffer, UTType.gif.identifier as CFString, 1, nil) else {
            throw RecordingError.encodingFailed
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw RecordingError.encodingFailed }
        let frame = try Self.imageBlock(buffer as Data)
        // 静止选区也输出动画；单帧延时超过 GIF 的 16 位上限时拆成相同的画面。
        var remaining = delay
        var limit: Int64 = onlyFrame && delay >= 4 ? min(delay / 2, 65535) : 65535
        while remaining > 0 {
            let ticks = min(remaining, limit)
            let control = Data([0x21, 0xf9, 4, 0x04, UInt8(ticks & 255), UInt8(ticks >> 8), 0, 0])
            try file.write(contentsOf: control)
            try file.write(contentsOf: frame)
            remaining -= ticks
            limit = 65535
        }
    }

    func finish() throws {
        try file.write(contentsOf: Data([0x3b]))
        try file.close()
    }

    func cancel() {
        try? file.close()
    }

    private static func imageBlock(_ data: Data) throws -> Data {
        guard data.count > 13, data.last == 0x3b else { throw RecordingError.encodingFailed }
        let flags = data[10]
        let tableSize = flags & 0x80 == 0 ? 0 : (6 << Int(flags & 7))
        var offset = 13 + tableSize
        // 跳过 ImageIO 生成的扩展块，帧延时由录制时间线提供。
        while offset < data.count, data[offset] == 0x21 {
            offset += 2
            while true {
                guard offset < data.count else { throw RecordingError.encodingFailed }
                let count = Int(data[offset])
                offset += 1 + count
                if count == 0 { break }
            }
        }
        guard offset + 10 < data.count, data[offset] == 0x2c else { throw RecordingError.encodingFailed }
        let end = data.count - 1
        let packed = data[offset + 9]
        if packed & 0x80 != 0 { return data[offset..<end] }
        // 各帧由 ImageIO 独立量化，须把单张 GIF 的全局调色板改为本帧的局部调色板。
        guard tableSize > 0 else { throw RecordingError.encodingFailed }
        var block = Data(capacity: end - offset + tableSize)
        block.append(data[offset..<(offset + 9)])
        block.append(0x80 | (packed & 0x40) | (flags & 7))
        block.append(data[13..<(13 + tableSize)])
        block.append(data[(offset + 10)..<end])
        return block
    }
}
