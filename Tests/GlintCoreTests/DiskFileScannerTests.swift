import Foundation
import Testing
@testable import GlintCore

struct DiskFileScannerTests {
    private func makeTree(_ files: [(String, Int)], hidden: [String] = []) throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("glint-disk-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        for (path, size) in files {
            let url = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: url.path, contents: Data(count: size))
        }
        for path in hidden {
            let url = root.appendingPathComponent(path)
            FileManager.default.createFile(atPath: url.path, contents: Data(count: 10_000_000))
        }
        return root
    }

    @Test("按大小降序返回前 N 个文件，忽略隐藏文件")
    func topFilesBySize() throws {
        let root = try makeTree([
            ("a/big.bin", 300), ("b/mid.bin", 200), ("c/small.bin", 100), ("d/tiny.bin", 50),
        ], hidden: [".hidden.bin"])
        defer { try? FileManager.default.removeItem(at: root) }
        let result = DiskFileScanner.scan(root: root, limit: 3)
        #expect(result.map(\.name) == ["big.bin", "mid.bin", "small.bin"])
        #expect(result.map(\.bytes) == [300, 200, 100])
    }

    @Test("一次扫描覆盖主窗口三档数量，菜单栏仍显示前五个")
    func dashboardLimits() throws {
        let root = try makeTree((1...125).map { ("file-\($0)", $0) })
        defer { try? FileManager.default.removeItem(at: root) }
        let files = DiskFileScanner.scan(root: root, limit: DiskFileScanner.dashboardLimit)
        #expect(files.count == 100)
        #expect(DiskFileScanner.dashboardLimits == [10, 50, 100])
        for limit in DiskFileScanner.dashboardLimits {
            #expect(files.prefix(limit).map(\.bytes) == (1...limit).map { UInt64(126 - $0) })
        }
        #expect(DiskFileScanner.defaultLimit == 5)
        #expect(DiskFileScanner.scan(root: root) == Array(files.prefix(5)))
    }

    @Test("同大小时按路径字典序稳定排序")
    func tieBreakByPath() throws {
        let root = try makeTree([("z.bin", 100), ("a.bin", 100), ("m.bin", 100)])
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(DiskFileScanner.scan(root: root, limit: 5).map(\.name) == ["a.bin", "m.bin", "z.bin"])
    }

    @Test("空目录、limit 为 0 与不存在的根目录均返回空")
    func emptyCases() throws {
        let root = try makeTree([])
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(DiskFileScanner.scan(root: root).isEmpty)
        #expect(DiskFileScanner.scan(root: root, limit: 0).isEmpty)
        let missing = root.appendingPathComponent("missing")
        #expect(DiskFileScanner.scan(root: missing).isEmpty)
    }

    @Test("pathPrefix 从返回路径中剥掉，directory 随之变为 ~ 相对路径")
    func stripsPathPrefix() throws {
        let root = try makeTree([("Users/u/big.bin", 100)])
        defer { try? FileManager.default.removeItem(at: root) }
        // 枚举器返回的是解析过符号链接的真实路径；先无前缀扫一次拿到该形式，再用它做前缀。
        let real = try #require(DiskFileScanner.scan(root: root).first).path
        let prefix = String(real.dropLast("Users/u/big.bin".count))
        let entry = try #require(DiskFileScanner.scan(root: root, pathPrefix: prefix).first)
        #expect(entry.path == "/Users/u/big.bin")
        #expect(entry.directory == "/Users/u")
    }

    @Test("maxEntries 截断后仍返回已收集的最大者")
    func truncatesAtMaxEntries() throws {
        let root = try makeTree([("a.bin", 10), ("b.bin", 300), ("c.bin", 20)])
        defer { try? FileManager.default.removeItem(at: root) }
        // 截断后得到的是前缀子集，不会包含未访问到的文件，也不会崩。
        let full = DiskFileScanner.scan(root: root, limit: 5).map(\.path)
        let truncated = DiskFileScanner.scan(root: root, limit: 5, maxEntries: 2).map(\.path)
        #expect(full.count == 3)
        #expect(truncated.count < 3)
        #expect(truncated.allSatisfy { full.contains($0) })
    }

    @Test("切换卷取消遍历后不发布之前卷的部分结果")
    func cancellation() throws {
        let root = try makeTree([("a.bin", 100), ("b.bin", 200)])
        defer { try? FileManager.default.removeItem(at: root) }
        var count = 0
        let result = DiskFileScanner.scan(root: root) {
            count += 1
            return count == 2
        }
        #expect(count == 2)
        #expect(result.isEmpty)
    }

    @Test("目录与符号链接不计入")
    func skipsDirectoriesAndLinks() throws {
        let root = try makeTree([("real.bin", 500)])
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root.appendingPathComponent("dir"), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("link.bin"),
                                                   withDestinationURL: root.appendingPathComponent("real.bin"))
        let result = DiskFileScanner.scan(root: root, limit: 5)
        #expect(result.map(\.name) == ["real.bin"])
    }
}
