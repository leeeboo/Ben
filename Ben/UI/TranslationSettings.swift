import SwiftUI

struct TranslationSettings: View {
    @Bindable var settings: AppSettings
    @Environment(\.colorScheme) private var scheme
    @State private var confirmReset = false
    @FocusState private var editing: Bool

    var body: some View {
        SettingsHeading(title: "翻译偏好") { EmptyView() }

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
            HStack {
                Text("翻译提示词").fontWeight(.semibold)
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
            Text("使用 {{target_language}} 代入目标语言。")
                .settingNote().textSelection(.enabled).padding(.bottom, 15)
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
