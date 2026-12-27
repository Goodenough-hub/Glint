import AppKit
import SwiftUI

private final class ScreenPermission: ObservableObject {
    @Published var granted = CGPreflightScreenCaptureAccess()
}

struct AboutSettingsView: View {
    @StateObject private var permission = ScreenPermission()

    private var version: String {
        let info = Bundle.main.infoDictionary
        guard let version = info?["CFBundleShortVersionString"] as? String,
              let build = info?["CFBundleVersion"] as? String else { return "开发构建" }
        return "版本 \(version) (\(build))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(spacing: 9) {
                GlintMark(size: 70)
                Text("Glint").font(.system(size: 24, weight: .semibold))
                Text(version).foregroundStyle(Theme.sub)
                Text("本地构建，不支持在线更新").font(.system(size: 12)).foregroundStyle(Theme.sub)
            }
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            SettingsGroup("权限说明") {
                SettingRow("屏幕与系统音频录制", detail: "截图、录屏和文字识别需要屏幕录制权限。") {
                    BadgeText(text: permission.granted ? "已授权" : "未授权")
                    Button("打开系统设置", action: CaptureController.openScreenPermissionSettings)
                }
                Divider()
                SettingRow("麦克风", detail: "MP4 和 GIF 均不录制声音。") {
                    BadgeText(text: "无需授权")
                }
            }
            SettingsGroup("应用信息") {
                DisclosureGroup("开源许可与依赖") {
                    Text("Glint 使用 macOS 自带的 AppKit、SwiftUI、ScreenCaptureKit 和 Vision 等框架，不包含需要另附许可声明的第三方依赖。")
                        .foregroundStyle(Theme.sub)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 8)
                }.padding(.vertical, 15)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            permission.granted = CGPreflightScreenCaptureAccess()
        }
    }
}
