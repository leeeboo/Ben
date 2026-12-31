import AppKit
import SwiftUI

struct ActionSettings: View {
    let settings: AppSettings
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let actions = settings.enabledActions
        SettingsHeading(title: "划词功能") {
            Text("已启用 \(actions.count) / \(ActionCatalog.all.count)")
                .foregroundStyle(.secondary).monospacedDigit()
        }
        SettingsCard {
            ForEach(ActionCatalog.all, id: \.id) { action in
                if action.id != ActionCatalog.all.first?.id { Divider().padding(.leading, 43) }
                HStack(spacing: 12) {
                    Group {
                        if let conversion = action as? ConvertChineseAction {
                            Text(conversion.direction.target).font(.system(size: 16, weight: .semibold))
                        } else {
                            Image(systemName: action.systemImage).font(.system(size: 16))
                        }
                    }
                    .frame(width: 31, height: 31)
                    .foregroundStyle(Palette.accent(scheme))
                    .background(Palette.accent(scheme).opacity(0.11), in: RoundedRectangle(cornerRadius: 9))
                    SettingRow(title: action.title, detail: detail(action)) {
                        Toggle(action.title, isOn: Binding(
                            get: { settings.isActionEnabled(action.id) },
                            set: { settings.setAction(action.id, enabled: $0) }
                        )).labelsHidden()
                    }
                }
            }
        }
        VStack(spacing: 12) {
            if actions.isEmpty {
                Label("已全部关闭，选中文字时不会弹出浮窗。", systemImage: "pause.circle")
                    .foregroundStyle(.secondary).frame(height: 34)
            } else {
                ActionBarView(actions: actions)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("预览：" + actions.map(\.title).joined(separator: "、"))
                if !settings.isEnabled {
                    Button("划词已暂停，点此恢复") { settings.isEnabled = true }
                        .buttonStyle(SettingsButtonStyle())
                } else {
                    Text("浮窗预览 · 关闭所有功能即可停止划词").settingNote()
                }
            }
        }
        .frame(maxWidth: .infinity).padding(.vertical, 6)

        HStack {
            Text("简繁转换由 OpenCC 在本机完成。").settingNote()
            Spacer()
            Button("第三方许可") {
                if let url = Bundle.main.url(forResource: "THIRD_PARTY_NOTICES", withExtension: "txt") {
                    NSWorkspace.shared.open(url)
                }
            }.buttonStyle(.link)
        }.font(.caption)
    }

    private func detail(_ action: any SelectionAction) -> String {
        if let conversion = action as? ConvertChineseAction {
            return conversion.direction == .traditional ? "头发与发展 → 頭髮與發展" : "圖書館與閱讀 → 图书馆与阅读"
        }
        return "点击后将选中文字发送给设置中的翻译模型。"
    }
}
