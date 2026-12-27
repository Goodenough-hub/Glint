import GlintCore
import SwiftUI

struct CaptureSettingsView: View {
    @ObservedObject var preferences: Preferences
    let navigate: (SettingsPage) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            SettingsGroup("截图") {
                picker("默认保存位置", $preferences.capture.folder) { folder in
                    switch folder {
                    case .desktop: return "桌面"
                    case .downloads: return "下载"
                    case .documents: return "文稿"
                    case .ask: return "每次询问"
                    }
                }
                Divider()
                picker("图片格式", $preferences.capture.imageFormat) { format in
                    switch format {
                    case .png: return "PNG"
                    case .jpeg: return "JPEG"
                    case .tiff: return "TIFF"
                    }
                }
                Divider()
                picker("截图后", $preferences.capture.afterCapture, detail: actionDetail) { action in
                    switch action {
                    case .toolbar: return "显示操作栏"
                    case .copy: return "复制到剪贴板"
                    case .save: return "保存到文件"
                    case .pin: return "直接贴图"
                    }
                }
                Divider()
                picker("延时截图倒计时", $preferences.capture.delay) { "\($0.rawValue) 秒" }
            }
            SettingsGroup("录屏") {
                picker("MP4 帧率", $preferences.capture.frameRate) { "\($0.rawValue) fps" }
                Divider()
                picker("GIF 质量", $preferences.capture.gifQuality, detail: qualityDetail) { quality in
                    switch quality {
                    case .small: return "文件更小"
                    case .balanced: return "均衡"
                    case .high: return "画质优先"
                    }
                }
            }
            SettingsGroup("文字识别") {
                picker("识别语言", $preferences.capture.language, detail: "识别结果复制到剪贴板。") { language in
                    switch language {
                    case .simplifiedAndEnglish: return "简体中文 + 英语"
                    case .simplified: return "简体中文"
                    case .traditional: return "繁体中文"
                    case .english: return "英语"
                    }
                }
                Divider()
                SettingRow("截图与录屏快捷键") {
                    SettingsLink("编辑快捷键") { navigate(.shortcuts) }
                }
            }
        }
    }

    private var actionDetail: String {
        preferences.capture.afterCapture == .toolbar
            ? "区域截图可调整选区、标注和贴图，其他截图直接复制。"
            : "适用于区域、窗口、当前屏、滚动、延时和重复区域截图。"
    }

    private var qualityDetail: String {
        switch preferences.capture.gifQuality {
        case .small: return "减少每秒帧数，适合简单操作。"
        case .balanced: return "兼顾动画流畅度和文件大小。"
        case .high: return "保留更多画面细节，文件也会更大。"
        }
    }

    private func picker<Option: CaseIterable & Hashable>(
        _ title: String, _ selection: Binding<Option>, detail: String? = nil,
        label: @escaping (Option) -> String
    ) -> some View where Option.AllCases: RandomAccessCollection {
        SettingRow(title, detail: detail) {
            Picker(title, selection: selection) {
                ForEach(Option.allCases, id: \.self) { option in
                    Text(label(option)).tag(option)
                }
            }.labelsHidden().fixedSize()
        }
    }
}
