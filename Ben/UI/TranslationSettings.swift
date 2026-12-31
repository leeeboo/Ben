import SwiftUI

struct TranslationSettings: View {
    @Bindable var settings: AppSettings
    @Bindable var navigation: SettingsNavigation
    @Environment(\.colorScheme) private var scheme
    @State private var confirmReset = false
    @FocusState private var editing: Bool

    var body: some View {
        SettingsHeading(title: "翻译") {
            Text(settings.isActionEnabled(TranslateAction().id) ? "已启用" : "已关闭 · 仍可设置")
                .settingNote()
        }

        SettingsCard {
            HStack(spacing: 16) {
                languagePicker("首选目标语言", selection: $settings.primaryLanguage)
                Button { settings.swapLanguages() } label: {
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Palette.accent(scheme))
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(OverlayButtonStyle(tint: Palette.accent(scheme), fill: 0.11, radius: 10))
                .help("交换两种语言")
                .accessibilityLabel("交换两种语言")
                .padding(.top, 24)
                languagePicker("次选目标语言", selection: $settings.secondaryLanguage)
            }
            .padding(.vertical, 16)
            Divider()
            if settings.primaryLanguage == settings.secondaryLanguage {
                Label("两种语言相同，将始终翻译为\(settings.primaryLanguage.displayName)。", systemImage: "info.circle")
                    .settingNote().padding(.vertical, 13)
            } else {
                Text("默认译为「\(settings.primaryLanguage.displayName)」。原文为该语言时，改译为「\(settings.secondaryLanguage.displayName)」。")
                    .settingNote().padding(.vertical, 13)
            }
        }

        SettingsCard {
            SettingRow(title: "单次翻译上限", detail: "超出时只翻译前面的文字。") {
                Text("\(settings.maxInputCharacters.formatted()) 个字符").monospacedDigit()
                Stepper("单次翻译上限", value: $settings.maxInputCharacters, in: 1000...20000, step: 1000)
                    .labelsHidden()
            }
        }
        SettingsCard {
            let service = settings.providerPreset.displayName + " · " + settings.model
            SettingRow(title: "模型服务", detail: settings.isAPIConfigured ? service : "未配置，本地功能可直接使用。") {
                SettingsLink(title: settings.isAPIConfigured ? "管理" : "去配置") {
                    navigation.open(.page(.model))
                }
            }
        }
        SettingsCard {
            DisclosureGroup("自定义翻译提示词", isExpanded: $navigation.promptExpanded) {
                promptEditor
            }
            .padding(.vertical, 14)
        }
    }

    private var promptEditor: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("使用 {{target_language}} 代入目标语言。").settingNote().textSelection(.enabled)
                Spacer()
                Button("恢复默认") { confirmReset = true }
                    .buttonStyle(SettingsButtonStyle(subdued: true))
                    .disabled(settings.customSystemPrompt.isEmpty)
                    .alert("恢复内置提示词？", isPresented: $confirmReset) {
                        Button("取消", role: .cancel) {}
                        Button("恢复默认", role: .destructive) { settings.customSystemPrompt = "" }
                    } message: { Text("当前的自定义提示词将被清除。") }
            }
            .padding(.top, 12)
            TextEditor(text: $settings.customSystemPrompt)
                .accessibilityLabel("自定义翻译提示词")
                .focused($editing)
                .font(.system(size: 13))
                .scrollContentBackground(.hidden)
                .padding(8)
                .frame(height: 128)
                .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 9))
                .overlay(alignment: .topLeading) {
                    if settings.customSystemPrompt.isEmpty {
                        Text("留空使用内置提示词，自动区分单词释义和整句翻译。")
                            .foregroundStyle(.secondary).padding(13).allowsHitTesting(false)
                    }
                }
                .overlay(RoundedRectangle(cornerRadius: 9)
                    .strokeBorder(editing ? Palette.accent(scheme) : .primary.opacity(0.09))
                    .allowsHitTesting(false))
                .padding(.vertical, 10)
        }
    }

    private func languagePicker(_ title: String, selection: Binding<TranslationLanguage>) -> some View {
        VStack(spacing: 9) {
            Text(title).fontWeight(.medium)
            Picker(title, selection: selection) {
                ForEach(TranslationLanguage.allCases) { language in
                    Text(language.displayName).tag(language)
                }
            }
            .labelsHidden().controlSize(.large).frame(maxWidth: .infinity)
        }
    }
}
