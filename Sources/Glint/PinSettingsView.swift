import GlintCore
import SwiftUI

private extension PinPreferences.DoubleClick {
    var title: String {
        switch self {
        case .close: "关闭贴图"
        case .originalSize: "缩放到原始大小"
        case .hide: "隐藏贴图"
        case .halfOpacity: "切换半透明"
        }
    }
}

struct PinSettingsView: View {
    @ObservedObject var preferences: Preferences
    let state: AppState
    let navigate: (SettingsPage) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            PinPreview(preferences: preferences.pin)
            SettingsGroup("贴图外观") {
                SettingRow("不透明度") {
                    HStack(spacing: 10) {
                        Slider(value: $preferences.pin.opacity, in: 20...100, step: 1) {
                            Text("不透明度")
                        }
                        .labelsHidden()
                        .frame(width: 130)
                        .accessibilityValue("\(Int(preferences.pin.opacity))%")
                        Text("\(Int(preferences.pin.opacity))%")
                            .monospacedDigit()
                            .frame(width: 40, alignment: .trailing)
                    }
                }
                Divider()
                SettingRow("默认缩放", detail: "区域截图按选区原大小贴出。") {
                    Picker("默认缩放", selection: $preferences.pin.scale) {
                        ForEach(PinPreferences.Scale.allCases, id: \.self) { scale in
                            Text("\(scale.rawValue)%").tag(scale)
                        }
                    }.labelsHidden().fixedSize()
                }
                Divider()
                SettingRow("显示浅蓝色边框") {
                    Toggle("显示浅蓝色边框", isOn: $preferences.pin.showBorder)
                        .labelsHidden().toggleStyle(.switch)
                }
                Divider()
                SettingRow("显示光晕和阴影") {
                    Toggle("显示光晕和阴影", isOn: $preferences.pin.showShadow)
                        .labelsHidden().toggleStyle(.switch)
                }
            }
            SettingsGroup("操作") {
                SettingRow("双击贴图") {
                    Picker("双击贴图", selection: $preferences.pin.doubleClick) {
                        ForEach(PinPreferences.DoubleClick.allCases, id: \.self) { action in
                            Text(action.title).tag(action)
                        }
                    }.labelsHidden().fixedSize()
                }
                Divider()
                SettingRow("从剪贴板贴图") {
                    SettingsLink(state.shortcuts[.pinClipboard] ?? CaptureShortcuts()[.pinClipboard].label) {
                        navigate(.shortcuts)
                    }
                }
            }
        }
    }
}

private struct PreviewOutline: NSViewRepresentable {
    let preferences: PinPreferences

    func makeNSView(context: Context) -> PinOutlineView { PinOutlineView() }

    func updateNSView(_ view: PinOutlineView, context: Context) {
        view.showBorder = preferences.showBorder
        view.showShadow = preferences.showShadow
    }
}

private final class PinPreviewModel: ObservableObject {
    @Published var pin = PinPresentation()
}

private struct PinPreview: View {
    let preferences: PinPreferences
    @StateObject private var model = PinPreviewModel()

    var body: some View {
        let size = model.pin.size(for: preferences, original: CGSize(width: 198, height: 106))
        let outline = RoundedRectangle(cornerRadius: PinOutlineView.radius, style: .circular)
        let dismissed = model.pin.activeAction == .hide || model.pin.activeAction == .close
        Canvas { context, bounds in
            var dots = Path()
            for y in stride(from: 6, to: bounds.height, by: 12) {
                for x in stride(from: 6, to: bounds.width, by: 12) {
                    dots.addEllipse(in: CGRect(x: x - 1, y: y - 1, width: 2, height: 2))
                }
            }
            context.fill(dots, with: .color(Theme.key.opacity(0.16)))
        }
        .frame(height: 166)
        .background(Color.glint(light: 0xEFF4F3, dark: 0x233430))
        .overlay {
            if !dismissed {
                Color.clear
                    .frame(width: size.width, height: size.height)
                    .background(PreviewLandscape())
                    .clipShape(outline)
                    .background {
                        PreviewOutline(preferences: preferences)
                            .padding(-PinOutlineView.padding)
                            .allowsHitTesting(false)
                    }
                    .opacity(model.pin.opacity(for: preferences))
                    .contentShape(outline)
                    .onTapGesture(count: 2, perform: doubleClick)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("贴图预览")
                    .accessibilityAction(named: Text(preferences.doubleClick.title), doubleClick)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            Group {
                if dismissed {
                    Button("重新显示") { model.pin = PinPresentation() }.buttonStyle(.link)
                } else {
                    Text(model.pin.activeAction == nil ? "双击图片试用" : "再次双击还原")
                        .foregroundStyle(Theme.sub)
                }
            }
            .font(.system(size: 12))
            .padding(.trailing, 12)
            .padding(.bottom, 9)
        }
        .clipShape(RoundedRectangle(cornerRadius: 13))
        .onChange(of: preferences) { old, new in model.pin.update(from: old, to: new) }
    }

    private func doubleClick() {
        model.pin.doubleClick(preferences.doubleClick)
    }
}
