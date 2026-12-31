import SwiftUI

struct ModelSettings: View {
    @Bindable var settings: AppSettings
    var compact = false
    private struct KeyEditorTarget: Identifiable { let id: String }
    @State private var editingKey: KeyEditorTarget?
    @State private var testTask: Task<Void, Never>?
    @State private var feedback: String?
    @State private var failed = false
    @Environment(\.colorScheme) private var scheme
    private var accent: Color { Palette.accent(scheme) }

    var body: some View {
        SettingsHeading(title: compact ? "配置翻译服务" : "模型服务") {
            Button {
                if testTask != nil { resetTest() } else { testConnection() }
            } label: {
                if testTask != nil {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("停止测试")
                    }
                } else {
                    Label("测试连接", systemImage: "bolt")
                }
            }
            .buttonStyle(SettingsButtonStyle())
            .disabled(testTask == nil && !settings.isAPIConfigured)
        }

        if !compact { testFeedback }

        SettingsCard {
            serviceFields
            Divider()
            ModelPickerRow(settings: settings, compact: compact)
            if compact {
                Divider()
                ReasoningRow(settings: settings, compact: true)
            }
        }
        .onChange(of: settings.currentLLMConfig()) { resetTest() }
        .onChange(of: settings.providerPreset) { resetTest() }
        .onDisappear { resetTest() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { note in
            if let window = note.object as? NSWindow,
               compact ? window is OnboardingWindow : window is SettingsWindow { resetTest() }
        }

        if compact {
            testFeedback
        } else {
            advancedSettings
        }
    }

    @ViewBuilder private var testFeedback: some View {
        if let feedback {
            Label(feedback, systemImage: failed ? "exclamationmark.circle" : "checkmark.circle")
                .foregroundStyle(failed ? .red : accent)
                .font(.callout).lineLimit(compact ? 2 : nil)
                .fixedSize(horizontal: false, vertical: true).textSelection(.enabled).help(feedback)
        }
    }

    @ViewBuilder private var serviceFields: some View {
        SettingRow(title: "服务商", compact: compact) {
            Picker("服务商", selection: Binding(get: { settings.providerPreset }, set: { preset in
                if preset != settings.providerPreset { settings.applyPreset(preset) }
            })) {
                ForEach(LLMProviderPreset.allCases) { preset in
                    Text(preset.displayName).tag(preset)
                }
            }.labelsHidden().fixedSize()
        }
        Divider()
        HStack(spacing: 12) {
            Text("接口地址").fontWeight(.medium).frame(width: 75, alignment: .leading)
            TextField("API Base URL", text: $settings.baseURL, prompt: Text("https://api.openai.com/v1"))
                .settingField()
        }.padding(.vertical, compact ? 6 : 11)
        if settings.credentialAccount == nil {
            Text("请输入完整的 HTTP 或 HTTPS 地址。")
                .font(.callout).foregroundStyle(.orange).padding(.bottom, 10)
        }
        Divider()
        SettingRow(title: "API Key", compact: compact) {
            if settings.apiKey.isEmpty {
                Text(settings.providerPreset.requiresAPIKey ? "未填写" : "可选").settingNote()
            } else {
                Label("已存入钥匙串", systemImage: "lock.fill").settingNote()
            }
            Button(settings.apiKey.isEmpty ? "填写…" : "管理…") {
                editingKey = settings.credentialAccount.map(KeyEditorTarget.init)
            }
            .buttonStyle(SettingsButtonStyle())
            .disabled(settings.credentialAccount == nil)
            .sheet(item: $editingKey) { target in
                CredentialEditor(settings: settings, account: target.id)
            }
        }
    }

    private var advancedSettings: some View {
        SettingsCard {
            DisclosureGroup("高级参数") {
                ReasoningRow(settings: settings)
                Divider()
                SettingRow(title: "自定义温度", detail: settings.useCustomTemperature ? nil : "关闭时使用模型默认值。") {
                    if settings.useCustomTemperature {
                        Slider(value: $settings.temperature, in: 0...1, step: 0.1)
                            .frame(maxWidth: 185).accessibilityLabel("温度")
                        Text(settings.temperature, format: .number.precision(.fractionLength(1))).monospacedDigit()
                    }
                    Toggle("自定义温度", isOn: $settings.useCustomTemperature).labelsHidden()
                }
            }
            .padding(.vertical, 14)
        }
    }

    private func resetTest() {
        testTask?.cancel()
        testTask = nil
        feedback = nil
    }

    private func testConnection() {
        feedback = nil
        let config = settings.currentLLMConfig()
        let start = Date()
        testTask = Task {
            do {
                let sample = try await LLMClient().testConnection(config: config)
                guard !Task.isCancelled else { return }
                failed = false
                feedback = "连接成功 · \(Int(Date().timeIntervalSince(start) * 1000)) ms　Hello → \(sample)"
            } catch {
                guard !Task.isCancelled else { return }
                failed = true
                feedback = error.localizedDescription
            }
            testTask = nil
        }
    }
}

private struct CredentialEditor: View {
    @Bindable var settings: AppSettings
    let account: String
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""
    @State private var confirmRemoval = false
    @State private var error: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(settings.apiKey.isEmpty ? "填写 API Key" : "管理 API Key").font(.title2.bold())
            Text("\(settings.providerPreset.displayName) · \(settings.baseURL)").settingNote()
            SecureField("输入新的 API Key", text: $draft)
                .focused($focused).textFieldStyle(.roundedBorder).controlSize(.large)
            Text("密钥保存在本机钥匙串中，仅用于当前服务商和接口地址。").settingNote()
            if let error { Text(error).font(.callout).foregroundStyle(.red) }
            HStack {
                if !settings.apiKey.isEmpty {
                    Button("移除密钥", role: .destructive) { confirmRemoval = true }
                        .tint(.red)
                        .confirmationDialog("从钥匙串移除当前密钥？", isPresented: $confirmRemoval, titleVisibility: .visible) {
                            Button("移除密钥", role: .destructive) { save("") }
                            Button("取消", role: .cancel) {}
                        }
                }
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("保存") { save(draft.trimmingCharacters(in: .whitespacesAndNewlines)) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(24).frame(width: 420)
        .background(Palette.surface(scheme))
        .onAppear { focused = true }
        .onChange(of: settings.credentialAccount) { dismiss() }
    }

    private func save(_ key: String) {
        guard account == settings.credentialAccount else { dismiss(); return }
        settings.apiKey = key
        if let message = settings.keychainErrorMessage { error = message } else { dismiss() }
    }
}
