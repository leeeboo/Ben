import SwiftUI

enum SelectionSample: String, CaseIterable {
    case chinese = "中文"
    case english = "英文"

    var text: String { self == .chinese ? "图书馆" : "library" }

    @MainActor func actions(in settings: AppSettings) -> [any SelectionAction] {
        let sample = SelectionContext(text: text, selectionBounds: nil, anchorPoint: .zero,
                                      sourceBundleIdentifier: nil, sourceAppName: nil,
                                      extractionMethod: .accessibility)
        return ActionCatalog.available(settings.enabledActions, for: sample)
    }
}

struct ActionSettings: View {
    let settings: AppSettings
    @Bindable var navigation: SettingsNavigation
    let status: SelectionStatus
    @Environment(\.colorScheme) private var scheme
    @State private var example: String?
    private var accent: Color { Palette.accent(scheme) }
    private var needsModel: Bool {
        !settings.isAPIConfigured && ActionCatalog.entries.contains {
            $0.processing == .model && settings.isActionEnabled($0.id)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: needsModel ? 10 : 15) {
            SettingsHeading(title: "划词功能") {
                Text("已启用 \(settings.enabledActions.count) / \(ActionCatalog.entries.count)")
                    .foregroundStyle(.secondary).monospacedDigit()
            }
            if needsModel {
                HStack {
                    Label("请配置模型服务，本地功能可直接使用。", systemImage: "info.circle")
                        .foregroundStyle(.secondary).font(.system(size: 12))
                    Spacer()
                    Button("去配置") { navigation.open(.page(.model)) }
                        .buttonStyle(SettingsButtonStyle())
                }
            }
            ScrollView {
                SettingsCard {
                    VStack(spacing: 0) {
                        ForEach(ActionCatalog.entries) { entry in
                            actionRow(entry).id(entry.id)
                        }
                    }
                    .scrollTargetLayout()
                }
            }
            .scrollPosition(id: $navigation.topActionID, anchor: .top)
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: CGFloat(ActionCatalog.entries.count * 72 + 2))
            .layoutPriority(1)
            preview
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func actionRow(_ entry: ActionCatalog.Entry) -> some View {
        let action = entry.action
        let missing = entry.processing == .model && !settings.isAPIConfigured
        let modelColor: Color = scheme == .dark ? Color(red: 0.69, green: 0.79, blue: 1) : .indigo
        let color: Color = missing ? (scheme == .dark ? .orange : .brown) : entry.processing == .model ? modelColor : accent
        return HStack(spacing: 12) {
            Image(systemName: action.systemImage)
                .font(.system(size: 17, weight: .medium))
                .frame(width: 35, height: 35)
                .foregroundStyle(accent)
                .background(accent.opacity(0.11), in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(action.title).font(.system(size: 14, weight: .semibold))
                    Text(missing ? "待配置" : entry.processing.rawValue)
                        .font(.system(size: 10, weight: .medium))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .foregroundStyle(color).background(color.opacity(0.11), in: RoundedRectangle(cornerRadius: 5))
                }
                Text(entry.summary(settings)).settingNote()
            }
            Spacer(minLength: 0)
            if let configuration = entry.configuration {
                SettingsLink(title: "设置") { navigation.open(.detail(configuration)) }
                    .accessibilityLabel(action.title + "设置")
            }
            Toggle(action.title, isOn: Binding(
                get: { settings.isActionEnabled(entry.id) },
                set: { settings.setAction(entry.id, enabled: $0) }
            )).labelsHidden()
        }
        .frame(minHeight: 72)
        .overlay(alignment: .top) {
            if entry.id != ActionCatalog.entries.first?.id { Divider().padding(.leading, 47) }
        }
    }

    private var preview: some View {
        VStack(spacing: 10) {
            HStack {
                Text("浮窗预览").font(.system(size: 14, weight: .semibold))
                Spacer()
                Picker("示例选区", selection: $navigation.sample) {
                    ForEach(SelectionSample.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 126)
            }
            VStack(spacing: 14) {
                previewBar.frame(height: 34)
                sampleText
            }
            .frame(maxWidth: .infinity, minHeight: 92, maxHeight: 146)
            .background {
                let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
                shape.fill(LinearGradient(colors: [accent.opacity(0.065), Palette.surface(scheme).opacity(0.85)],
                                          startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(shape.strokeBorder(.primary.opacity(0.085)))
            }
            Label("仅使用示例文字，不会请求模型或修改剪贴板。", systemImage: "info.circle")
                .settingNote().frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private var previewBar: some View {
        switch status {
        case .empty:
            Text("开启任意功能即可预览").foregroundStyle(.secondary)
        case .paused:
            Button("划词已暂停，点此恢复") { settings.isEnabled = true }
                .buttonStyle(SettingsButtonStyle())
        case .needsPermission:
            Button("前往通用设置授予辅助功能权限") { navigation.open(.page(.general)) }
                .buttonStyle(SettingsButtonStyle())
        case .active:
            let actions = navigation.sample.actions(in: settings)
            if actions.isEmpty {
                HStack {
                    Text("此选区没有可用功能").foregroundStyle(.secondary)
                    Button("试试中文") { navigation.sample = .chinese }.buttonStyle(SettingsButtonStyle())
                }
            } else {
                // Sample buttons never call execute(), the model or the pasteboard.
                ActionBarView(actions: actions) { action in
                    guard let entry = ActionCatalog.entries.first(where: { $0.id == action.id }) else { return }
                    if entry.processing == .model && !settings.isAPIConfigured {
                        navigation.open(.page(.model))
                    } else {
                        example = entry.example(navigation.sample.text)
                    }
                }
                .shadow(color: .black.opacity(0.18), radius: 5, y: 3)
                .popover(isPresented: Binding(get: { example != nil }, set: { if !$0 { example = nil } })) {
                    VStack(alignment: .leading, spacing: 7) {
                        Text("结果示例").settingNote()
                        Text(example ?? "").font(.headline)
                    }.padding(16).frame(minWidth: 140)
                }
            }
        }
    }

    private var sampleText: some View {
        let chinese = navigation.sample == .chinese
        return HStack(spacing: 0) {
            Text(chinese ? "周六下午，我们一起去" : "Meet me at the ")
            Text(navigation.sample.text)
                .foregroundStyle(.primary)
                .padding(.horizontal, 3).padding(.vertical, 2)
                .background(Color.blue.opacity(0.24))
                .overlay(alignment: .leading) { handle(atTop: true) }
                .overlay(alignment: .trailing) { handle(atTop: false) }
            Text(chinese ? "看书吧。" : " tomorrow.")
        }
        .font(.system(size: 15)).foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
    }

    private func handle(atTop: Bool) -> some View {
        Rectangle().frame(width: 1.5)
            .overlay(alignment: atTop ? .top : .bottom) {
                Circle().frame(width: 5, height: 5).offset(y: atTop ? -2 : 2)
            }
            .foregroundStyle(Color.blue)
    }
}
