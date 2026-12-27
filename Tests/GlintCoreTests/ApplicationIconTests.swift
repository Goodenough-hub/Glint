import Foundation
import ImageIO
import Testing

@Test("应用图标能解码为搜索列表小图和 Retina 大图")
func applicationIconSizes() throws {
    let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let data = try Data(contentsOf: root.appendingPathComponent("Info.plist"))
    let info = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
    let file = try #require(info?["CFBundleIconFile"] as? String)
    let url = root.appendingPathComponent("Resources").appendingPathComponent(file)
    let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
    var sizes = Set<Int>()
    for index in 0..<CGImageSourceGetCount(source) {
        let image = try #require(CGImageSourceCreateImageAtIndex(source, index, nil))
        #expect(image.width == image.height)
        sizes.insert(image.width)
    }
    #expect(sizes.isSuperset(of: [16, 32, 64, 128, 256, 512, 1024]))
}
