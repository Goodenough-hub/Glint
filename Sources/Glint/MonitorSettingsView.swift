import Combine
import GlintCore
import SwiftUI

private final class VolumeList: ObservableObject {
    @Published private(set) var volumes: [LocalVolume] = []

    init() {
        LocalVolume.changes.map { _ in () }.prepend(())
            .receive(on: DispatchQueue(label: "app.glint.volume-list", qos: .utility))
            .map { LocalVolume.mounted() }
            .receive(on: DispatchQueue.main)
            .assign(to: &$volumes)
    }
}

struct MonitorSettingsView: View {
    @ObservedObject var preferences: Preferences
    let navigate: (SettingsPage) -> Void
    @StateObject private var volumeList = VolumeList()

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            SettingsGroup("采样") {
                SettingRow("实时数据", detail: "查看 CPU、内存、存储和网络的变化。") {
                    SettingsLink("资源概览") { navigate(.dashboard) }
                }
                Divider()
                SettingRow("后台刷新间隔", detail: "间隔越长，后台耗电越少。") {
                    Picker("后台刷新间隔", selection: $preferences.monitor.backgroundInterval) {
                        ForEach(MonitorPreferences.Interval.allCases, id: \.self) { interval in
                            Text("\(interval.rawValue) 秒").tag(interval)
                        }
                    }.labelsHidden().fixedSize()
                }
                Divider()
                SettingRow("低电量模式", detail: "在通用设置中调整") {
                    SettingsLink(preferences.general.lowPower ? "自动降低频率" : "保持原频率") {
                        navigate(.general)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                formats
                Text("可在「菜单栏布局」中预览已启用模块的显示格式。")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.sub)
            }
            SettingsGroup("磁盘") {
                SettingRow("监控卷", detail: "仅列出已挂载的本地卷，容量每分钟刷新一次。") {
                    volumePicker
                }
                Divider()
                SettingRow("显示模块") {
                    SettingsLink("查看菜单栏预览") { navigate(.layout) }
                }
            }
        }
    }

    private var formats: some View {
        SettingsGroup("指标显示") {
            SettingRow("CPU", detail: "处理器占用比例") {
                Picker("CPU", selection: $preferences.monitor.cpu) {
                    Text("使用率").tag(MonitorPreferences.CPU.usage)
                    Text("用户 / 系统").tag(MonitorPreferences.CPU.split)
                }.labelsHidden().fixedSize()
            }
            Divider()
            SettingRow("内存", detail: "内存使用量") {
                Picker("内存", selection: $preferences.monitor.memory) {
                    Text("百分比").tag(MonitorPreferences.Memory.percentage)
                    Text("已用容量").tag(MonitorPreferences.Memory.used)
                }.labelsHidden().fixedSize()
            }
            Divider()
            SettingRow("SSD", detail: "监控卷存储空间") {
                Picker("SSD", selection: $preferences.monitor.disk) {
                    Text("已用比例").tag(MonitorPreferences.Disk.percentage)
                    Text("剩余空间").tag(MonitorPreferences.Disk.available)
                }.labelsHidden().fixedSize()
            }
            Divider()
            SettingRow("网络", detail: "下载和上传速率单位") {
                Picker("网络", selection: $preferences.monitor.network) {
                    Text("自动").tag(MonitorPreferences.Network.automatic)
                    Text("KB/s").tag(MonitorPreferences.Network.kilobytes)
                    Text("MB/s").tag(MonitorPreferences.Network.megabytes)
                }.labelsHidden().fixedSize()
            }
            Divider()
            SettingRow("概览底部卡片", detail: "菜单栏面板首页下方显示的内容") {
                Picker("概览底部卡片", selection: $preferences.monitor.homeCard) {
                    ForEach(MonitorPreferences.HomeCard.allCases) { card in
                        Text(card.title).tag(card)
                    }
                }.labelsHidden().fixedSize()
            }
        }
    }

    private var volumePicker: some View {
        let volumes = volumeList.volumes
        let selected = preferences.monitor.volumeID
        return Picker("监控卷", selection: $preferences.monitor.volumeID) {
            if !volumes.contains(where: { $0.id == selected }) {
                Text(volumes.isEmpty ? "无可用卷" : "监控卷不可用").tag(selected).disabled(true)
            }
            ForEach(volumes) { volume in
                Text(volume.name).tag(volume.id)
            }
        }
        .labelsHidden()
        .frame(width: 176)
        .disabled(volumes.isEmpty)
    }
}
