import AppKit
import Combine

struct LocalVolume: Identifiable {
    let id: String
    let name: String
    let url: URL

    private init?(_ url: URL) {
        guard let values = try? url.resourceValues(forKeys: [.volumeIsLocalKey, .volumeNameKey, .volumeUUIDStringKey]),
              values.volumeIsLocal == true else { return nil }
        self.url = url
        // 启动卷始终跟随本机；其它卷优先按 UUID 识别，避免改名后监控到同名的新卷。
        id = url.path == "/" ? "/" : (values.volumeUUIDString ?? url.path)
        name = values.volumeName ?? url.path
    }

    static func mounted() -> [LocalVolume] {
        var urls = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: [.volumeIsLocalKey, .volumeNameKey, .volumeUUIDStringKey],
            options: .skipHiddenVolumes
        ) ?? []
        if !urls.contains(where: { $0.path == "/" }) {
            urls.insert(URL(fileURLWithPath: "/"), at: 0)
        }
        var ids = Set<String>()
        return urls.compactMap { url in
            guard let volume = LocalVolume(url), ids.insert(volume.id).inserted else { return nil }
            return volume
        }
    }

    static func selected(id: String) -> LocalVolume? {
        if id == "/" { return LocalVolume(URL(fileURLWithPath: "/")) }
        return mounted().first { $0.id == id }
    }

    static var changes: AnyPublisher<Notification, Never> {
        let center = NSWorkspace.shared.notificationCenter
        return center.publisher(for: NSWorkspace.didMountNotification)
            .merge(with: center.publisher(for: NSWorkspace.didUnmountNotification),
                   center.publisher(for: NSWorkspace.didRenameVolumeNotification))
            .eraseToAnyPublisher()
    }
}
