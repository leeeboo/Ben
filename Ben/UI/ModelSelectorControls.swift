import SwiftUI

/// A picker can come and go without changing the model or the shared session cache.
@MainActor @Observable
final class ModelListLoader {
    private(set) var loading = false
    private(set) var error: String?

    static func missingInput(_ settings: AppSettings) -> String? {
        guard settings.credentialAccount != nil else { return "请先填写有效的接口地址。" }
        if settings.providerPreset.requiresAPIKey && settings.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "请先填写 API Key。"
        }
        return nil
    }

    func load(settings: AppSettings, refresh: Bool,
              fetch: (String, String) async throws -> [LLMModelInfo]) async {
        guard !Task.isCancelled, !loading, refresh || settings.availableModels.isEmpty else { return }
        if let missing = Self.missingInput(settings) {
            error = missing
            return
        }
        let account = settings.credentialAccount
        let key = settings.apiKey
        error = nil
        loading = true
        defer { loading = false }
        do {
            let models = try await fetch(settings.baseURL, key)
            guard !Task.isCancelled, settings.credentialAccount == account, settings.apiKey == key else { return }
            guard !models.isEmpty else {
                error = "服务未返回可用模型。"
                return
            }
            settings.availableModels = models
        } catch {
            guard !Task.isCancelled, settings.credentialAccount == account, settings.apiKey == key else { return }
            // An incompatible server can return a whole HTML page or a JSON body.
            // Show the HTTP status without echoing its payload into the picker.
            switch error {
            case let LLMClientError.httpError(status, _):
                self.error = LLMClientError.httpError(statusCode: status, message: "").localizedDescription
            case is DecodingError:
                self.error = "无法识别服务返回的模型列表。"
            default:
                self.error = error.localizedDescription
            }
        }
    }
}

struct ModelPickerRow: View {
    @Bindable var settings: AppSettings
    var compact = false
    @State private var showingModels = false
    @Environment(\.colorScheme) private var scheme
    @FocusState private var focused: Bool
    private var accent: Color { Palette.accent(scheme) }

    var body: some View {
        HStack(spacing: 12) {
            Text("模型").fontWeight(.medium).frame(width: 75, alignment: .leading)
            HStack(spacing: 0) {
                TextField("模型名称", text: $settings.model, prompt: Text("输入或选择模型"))
                    .textFieldStyle(.plain)
                    .focused($focused)
                    .padding(.horizontal, 9)
                    .onKeyPress(.downArrow) {
                        showingModels = true
                        return .handled
                    }
                Divider().frame(height: 16)
                Button { showingModels.toggle() } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(accent)
                        .frame(width: 32, height: 28)
                }
                .buttonStyle(OverlayButtonStyle(tint: accent))
                .help("浏览和搜索模型")
                .accessibilityLabel("选择模型")
            }
            .frame(height: 30)
            .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8)
                .strokeBorder(focused || showingModels ? accent : .primary.opacity(0.10)).allowsHitTesting(false))
            .popover(isPresented: $showingModels, arrowEdge: .bottom) {
                ModelListPopover(settings: settings) { item in
                    settings.model = item.id
                    if !item.supportedReasoningEfforts.contains(settings.reasoningEffort) {
                        settings.reasoningEffort = .auto
                    }
                    showingModels = false
                }
            }
        }
        .padding(.vertical, compact ? 6 : 11)
        .onChange(of: showingModels) { _, open in
            if !open { focused = true }
        }
        .onChange(of: settings.credentialAccount) { showingModels = false }
        .onChange(of: settings.apiKey) { showingModels = false }
        .onDisappear { showingModels = false }
        .onChange(of: settings.model) { _, _ in
            if !settings.reasoningEffortOptionsForCurrentModel.contains(settings.reasoningEffort) {
                settings.reasoningEffort = .auto
            }
        }
    }
}

struct ReasoningRow: View {
    @Bindable var settings: AppSettings
    var compact = false

    private var effortOptions: [ReasoningEffort] {
        var options = settings.reasoningEffortOptionsForCurrentModel
        if !options.contains(settings.reasoningEffort) {
            options.append(settings.reasoningEffort)
        }
        return options
    }

    var body: some View {
        SettingRow(title: "思考强度", detail: compact ? nil : "降低强度通常能更快获得译文。", compact: compact) {
            Picker("思考强度", selection: $settings.reasoningEffort) {
                ForEach(effortOptions) { effort in
                    Text(effort == .auto ? "模型默认" : effort.displayName).tag(effort)
                }
            }
            .labelsHidden().fixedSize()
        }
    }
}

private struct ModelListPopover: View {
    let settings: AppSettings
    let select: (LLMModelInfo) -> Void
    @State private var loader = ModelListLoader()
    @State private var refreshID = 0
    @State private var search = ""
    @State private var highlighted: String?
    @FocusState private var searching: Bool
    @Environment(\.colorScheme) private var scheme
    private var accent: Color { Palette.accent(scheme) }

    private var matches: [LLMModelInfo] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        if query.isEmpty { return settings.availableModels }
        return settings.availableModels.filter { $0.id.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        let results = matches
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("搜索模型", text: $search)
                    .textFieldStyle(.plain)
                    .focused($searching)
                    .onKeyPress(.downArrow) { move(1, in: results); return .handled }
                    .onKeyPress(.upArrow) { move(-1, in: results); return .handled }
                    .onSubmit {
                        if let match = results.first(where: { $0.id == highlighted }) {
                            select(match)
                        } else if !search.isEmpty, let first = results.first {
                            select(first)
                        }
                    }
                if !search.isEmpty {
                    Button { search = ""; searching = true } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("清除搜索")
                }
            }
            .padding(.horizontal, 14).frame(height: 42)
            Divider()

            if results.isEmpty {
                VStack(spacing: 9) {
                    if loader.loading {
                        ProgressView().controlSize(.small)
                        Text("正在获取模型…")
                    } else if let error = loader.error {
                        Image(systemName: "exclamationmark.circle").foregroundStyle(.orange)
                        Text(error).lineLimit(4).help(error)
                        Text("也可以直接在模型框里输入名称。").font(.caption)
                    } else {
                        Text("没有匹配的模型")
                    }
                }
                .multilineTextAlignment(.center).foregroundStyle(.secondary).padding(16)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(results) { item in
                                modelRow(item).id(item.id)
                            }
                        }
                        .padding(6)
                    }
                    .onAppear {
                        if search.isEmpty { proxy.scrollTo(settings.model, anchor: .center) }
                    }
                    .onChange(of: search) {
                        if let first = results.first { proxy.scrollTo(first.id, anchor: .top) }
                    }
                    .onChange(of: highlighted) {
                        if let highlighted { proxy.scrollTo(highlighted) }
                    }
                }
            }
            Divider()
            HStack(spacing: 8) {
                if loader.loading && !results.isEmpty {
                    ProgressView().controlSize(.small)
                    Text("正在更新…")
                } else if let error = loader.error, !settings.availableModels.isEmpty {
                    Label("更新失败，保留上次列表", systemImage: "exclamationmark.circle")
                        .foregroundStyle(.orange).help(error)
                } else if !settings.availableModels.isEmpty {
                    Text("\(results.count) 个模型").monospacedDigit()
                }
                Spacer()
                Button { refreshID += 1 } label: {
                    Label(loader.error == nil ? "刷新" : "重试", systemImage: "arrow.clockwise")
                }
                .buttonStyle(SettingsButtonStyle())
                .disabled(loader.loading || ModelListLoader.missingInput(settings) != nil)
            }
            .font(.system(size: 12)).foregroundStyle(.secondary)
            .padding(.horizontal, 12).frame(height: 42)
        }
        .frame(width: 360, height: 304)
        .background(Palette.surface(scheme))
        .onAppear { searching = true }
        .onChange(of: search) { highlighted = nil }
        .task(id: refreshID) {
            await loader.load(settings: settings, refresh: refreshID > 0) { url, key in
                try await LLMClient().fetchModels(baseURL: url, apiKey: key)
            }
        }
    }

    private func move(_ offset: Int, in results: [LLMModelInfo]) {
        guard !results.isEmpty else { return }
        let current = highlighted ?? (search.isEmpty ? settings.model : nil)
        let index = results.firstIndex { $0.id == current } ?? (offset > 0 ? -1 : results.count)
        highlighted = results[min(max(0, index + offset), results.count - 1)].id
    }

    private func modelRow(_ item: LLMModelInfo) -> some View {
        let current = item.id == settings.model
        return Button { select(item) } label: {
            HStack(spacing: 8) {
                Text(item.id).lineLimit(1).truncationMode(.middle)
                    .font(.system(size: 12.5, weight: current ? .semibold : .regular))
                    .foregroundStyle(current ? accent : .primary)
                Spacer(minLength: 0)
                if item.supportsReasoningEffort {
                    Image(systemName: "brain").foregroundStyle(.secondary).help("支持思考强度")
                }
                if current { Image(systemName: "checkmark").foregroundStyle(accent) }
            }
            .padding(.horizontal, 9).frame(height: 30)
        }
        .buttonStyle(OverlayButtonStyle(tint: accent, fill: current ? 0.10 : 0))
        .overlay(RoundedRectangle(cornerRadius: 7)
            .strokeBorder(highlighted == item.id ? accent : .clear).allowsHitTesting(false))
        .help(item.id)
        .accessibilityAddTraits(current ? .isSelected : [])
    }
}
