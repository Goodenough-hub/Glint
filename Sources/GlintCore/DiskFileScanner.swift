import Foundation

/// 磁盘上的单个大文件。
public struct DiskFileEntry: Equatable, Identifiable, Sendable {
    public var path: String
    public var bytes: UInt64

    public init(path: String, bytes: UInt64) {
        self.path = path
        self.bytes = bytes
    }

    public var id: String { path }
    public var name: String { (path as NSString).lastPathComponent }

    /// 以用户主目录为根的目录路径（`~/...`），比绝对路径短且更可读。
    public var directory: String {
        let dir = (path as NSString).deletingLastPathComponent
        let home = NSHomeDirectory()
        return dir.hasPrefix(home) ? "~" + dir.dropFirst(home.count) : dir
    }
}

/// 在所选卷上找出占用最大的文件。纯逻辑：遍历、保留最大的 N 个。
public enum DiskFileScanner {
    public static let defaultLimit = 5
    // 扫描时一次保留最大档，主窗口切换数量只需截取前缀。
    public static let dashboardLimits = [10, 50, 100]
    public static let dashboardLimit = dashboardLimits.max() ?? defaultLimit

    /// 扫描 `root` 下的常规文件，返回最大的 `limit` 个（按字节数降序，同大小按路径升序）。
    /// - Parameters:
    ///   - root: 卷根目录。
    ///   - limit: 返回条目数。
    ///   - maxEntries: 最多访问的目录项数；默认不限制，仅在测试中用于构造截断场景。
    ///   - pathPrefix: 从返回路径中剥掉的前缀。启动卷从 Data 卷遍历时路径形如
    ///     `/System/Volumes/Data/Users/...`，剥掉后才是用户看到的 `/Users/...`。
    ///   - isCancelled: 切换卷时终止旧遍历，不返回部分结果。
    /// - Returns: 按 bytes 降序的条目；扫描失败或为空时返回 `[]`。
    public static func scan(
        root: URL,
        limit: Int = defaultLimit,
        maxEntries: Int = .max,
        pathPrefix: String = "",
        isCancelled: () -> Bool = { false }
    ) -> [DiskFileEntry] {
        guard limit > 0, maxEntries > 0,
              let enumerator = FileManager.default.enumerator(
                at: root, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                options: [.skipsHiddenFiles]
              ) else { return [] }
        var top = TopList(limit: limit)
        var visited = 0
        for case let url as URL in enumerator {
            if isCancelled() { return [] }
            visited += 1
            if visited > maxEntries { break }
            guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  values.isRegularFile == true,
                  let size = values.fileSize else { continue }
            top.push(DiskFileEntry(path: strip(url.path, prefix: pathPrefix), bytes: UInt64(max(0, size))))
        }
        return top.sorted()
    }

    /// 剥掉 `prefix`；前缀末尾有无 `/` 均可，结果始终以 `/` 开头。
    private static func strip(_ path: String, prefix: String) -> String {
        var prefix = prefix
        while prefix.hasSuffix("/") { prefix.removeLast() }
        guard !prefix.isEmpty, path.hasPrefix(prefix) else { return path }
        var rest = path.dropFirst(prefix.count)
        if !rest.hasPrefix("/") { rest = "/" + rest }
        return String(rest)
    }

    /// 保留最大的 `limit` 个条目，避免全量排序。
    struct TopList {
        let limit: Int
        private var items: [DiskFileEntry] = []

        init(limit: Int) { self.limit = limit }

        mutating func push(_ entry: DiskFileEntry) {
            if items.count < limit {
                items.append(entry)
                if items.count == limit { items.sort(by: Self.isSmaller) }
            } else if Self.isSmaller(items[0], entry) {
                items[0] = entry
                siftDown()
            }
        }

        /// 字节数降序；同大小时路径升序，保证结果稳定。
        func sorted() -> [DiskFileEntry] {
            items.sorted {
                $0.bytes != $1.bytes ? $0.bytes > $1.bytes : $0.path < $1.path
            }
        }

        private mutating func siftDown() {
            var index = 0
            while true {
                let left = index * 2 + 1, right = left + 1
                var smallest = index
                if left < items.count, Self.isSmaller(items[left], items[smallest]) { smallest = left }
                if right < items.count, Self.isSmaller(items[right], items[smallest]) { smallest = right }
                if smallest == index { return }
                items.swapAt(index, smallest)
                index = smallest
            }
        }

        /// `a` 小于 `b`：先比字节数，相同则路径字典序小者在前。
        static func isSmaller(_ a: DiskFileEntry, _ b: DiskFileEntry) -> Bool {
            a.bytes != b.bytes ? a.bytes < b.bytes : a.path < b.path
        }
    }
}
