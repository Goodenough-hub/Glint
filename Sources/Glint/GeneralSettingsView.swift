import AppKit
import ServiceManagement
import SwiftUI
import GlintCore

extension GeneralPreferences.Appearance {
    var appAppearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }

    fileprivate var title: String {
        switch self {
        case .system: "跟随系统"
        case .light: "浅色"
        case .dark: "深色"
        }
    }
}

// 登录项由系统管理。用户可以在系统设置中随时撤销，不在本地保存副本。
final class LoginItem: ObservableObject {
    @Published private(set) var status = SMAppService.mainApp.status
    @Published private(set) var failure: String?

    func refresh() {
        status = SMAppService.mainApp.status
        failure = nil
    }

    func setEnabled(_ enabled: Bool) {
        refresh()
        let registered = status == .enabled || status == .requiresApproval
        guard registered != enabled else { return }
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch {
            failure = "无法更改登录项：\(error.localizedDescription)"
        }
        status = SMAppService.mainApp.status
    }
}

struct GeneralSettingsView: View {
    @ObservedObject var preferences: Preferences
    @ObservedObject var login: LoginItem
    let navigate: (SettingsPage) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            SettingsGroup("外观") {
                SettingRow("主题") {
                    HStack(spacing: 18) {
                        ForEach(GeneralPreferences.Appearance.allCases, id: \.self) { option in
                            themeButton(option)
                        }
                    }
                }
                Divider()
                SettingRow("菜单栏样式", detail: "排列模块，设置颜色与间距") {
                    SettingsLink("调整布局") { navigate(.layout) }
                }
            }
            SettingsGroup("启动与运行") {
                SettingRow("登录时自动启动 Glint", detail: login.failure) {
                    if login.status == .requiresApproval {
                        Button("在系统设置中允许", action: SMAppService.openSystemSettingsLoginItems)
                            .buttonStyle(.link)
                    }
                    Toggle("登录时自动启动 Glint", isOn: Binding(
                        get: { login.status == .enabled || login.status == .requiresApproval },
                        set: login.setEnabled
                    )).labelsHidden().toggleStyle(.switch)
                }
                Divider()
                SettingRow("启动时打开设置窗口", detail: "关闭后可从菜单栏右键菜单打开。所有入口隐藏时，启动仍会显示设置。") {
                    Toggle("启动时打开设置窗口", isOn: $preferences.general.openAtLaunch)
                        .labelsHidden().toggleStyle(.switch)
                }
                Divider()
                SettingRow("低电量时降低采样频率", detail: "使用低电量模式时，后台采样间隔至少为 10 秒。") {
                    Toggle("低电量时降低采样频率", isOn: $preferences.general.lowPower)
                        .labelsHidden().toggleStyle(.switch)
                }
            }
            SettingsGroup("快捷操作") {
                SettingRow("全局快捷键", detail: "为截图、录屏、文字识别和贴图设置快捷键") {
                    SettingsLink("自定义") { navigate(.shortcuts) }
                }
            }
        }
        .onAppear { login.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            login.refresh()
        }
    }

    private func themeButton(_ option: GeneralPreferences.Appearance) -> some View {
        let selected = preferences.general.appearance == option
        let light = Color(nsColor: NSColor(hex: 0xEFF4F3))
        let dark = Color(nsColor: NSColor(hex: 0x233430))
        let shape = RoundedRectangle(cornerRadius: 7)
        return Button { preferences.general.appearance = option } label: {
            VStack(spacing: 6) {
                HStack(spacing: 0) {
                    (option == .dark ? dark : light)
                    (option == .light ? light : dark)
                }
                .frame(width: 68, height: 43)
                .overlay(alignment: .leading) {
                    Theme.ok.opacity(0.22).frame(width: 20)
                }
                .overlay(alignment: .topLeading) {
                    HStack(spacing: 2) {
                        ForEach(0..<3, id: \.self) { _ in Circle().frame(width: 3, height: 3) }
                    }.foregroundStyle(Theme.ok).padding(4)
                }
                .clipShape(shape)
                .overlay(shape.strokeBorder(selected ? Theme.ok : Theme.line, lineWidth: selected ? 2 : 1))
                Text(option.title).font(.system(size: 12)).foregroundStyle(selected ? Theme.key : Theme.sub)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
