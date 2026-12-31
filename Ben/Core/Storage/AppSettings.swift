import Foundation
import Observation
import ServiceManagement

public enum LLMProviderPreset: String, CaseIterable, Identifiable, Sendable {
    case openAI = "openai"
    case deepSeek = "deepseek"
    case openRouter = "openrouter"
    case qwen = "qwen"
    case siliconFlow = "siliconflow"
    case ollama = "ollama"
    case lmStudio = "lmstudio"
    case custom = "custom"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .openAI: "OpenAI"
        case .deepSeek: "DeepSeek"
        case .openRouter: "OpenRouter"
        case .qwen: "通义千问 (DashScope)"
        case .siliconFlow: "SiliconFlow"
        case .ollama: "Ollama (本地)"
        case .lmStudio: "LM Studio (本地)"
        case .custom: "自定义 OpenAI 兼容"
        }
    }

    public var defaultBaseURL: String {
        switch self {
        case .openAI: "https://api.openai.com/v1"
        case .deepSeek: "https://api.deepseek.com/v1"
        case .openRouter: "https://openrouter.ai/api/v1"
        case .qwen: "https://dashscope.aliyuncs.com/compatible-mode/v1"
        case .siliconFlow: "https://api.siliconflow.cn/v1"
        case .ollama: "http://localhost:11434/v1"
        case .lmStudio: "http://localhost:1234/v1"
        case .custom: "https://api.openai.com/v1"
        }
    }

    public var defaultModel: String {
        switch self {
        case .openAI: "gpt-4o-mini"
        case .deepSeek: "deepseek-chat"
        case .openRouter: "openai/gpt-4o-mini"
        case .qwen: "qwen-plus"
        case .siliconFlow: "Qwen/Qwen2.5-72B-Instruct"
        case .ollama: "qwen2.5:7b"
        case .lmStudio: "local-model"
        case .custom: "gpt-4o-mini"
        }
    }

    public var requiresAPIKey: Bool {
        switch self {
        case .ollama, .lmStudio: false
        default: true
        }
    }
}

public enum TranslationLanguage: String, CaseIterable, Identifiable, Sendable {
    case zhHans = "zh-Hans"
    case zhHant = "zh-Hant"
    case en = "en"
    case ja = "ja"
    case ko = "ko"
    case fr = "fr"
    case de = "de"
    case es = "es"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .zhHans: "简体中文"
        case .zhHant: "繁體中文"
        case .en: "English"
        case .ja: "日本語"
        case .ko: "한국어"
        case .fr: "Français"
        case .de: "Deutsch"
        case .es: "Español"
        }
    }

    public var promptName: String {
        switch self {
        case .zhHans: "Simplified Chinese"
        case .zhHant: "Traditional Chinese"
        case .en: "English"
        case .ja: "Japanese"
        case .ko: "Korean"
        case .fr: "French"
        case .de: "German"
        case .es: "Spanish"
        }
    }
}

public enum ReasoningEffort: String, CaseIterable, Identifiable, Sendable, Codable {
    case auto = "auto"
    case none = "none"
    case minimal = "minimal"
    case low = "low"
    case medium = "medium"
    case high = "high"
    case xhigh = "xhigh"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .auto: "默认（不发送参数）"
        case .none: "关闭 (none)"
        case .minimal: "极低 (minimal)"
        case .low: "低 (low)"
        case .medium: "中 (medium)"
        case .high: "高 (high)"
        case .xhigh: "极高 (xhigh)"
        }
    }

    /// Value sent in OpenAI-compatible `reasoning_effort` JSON field, or `nil` for `.auto`.
    public var apiValue: String? {
        self == .auto ? nil : rawValue
    }
}

public struct LLMModelInfo: Identifiable, Sendable, Equatable, Hashable {
    public let id: String
    public let ownedBy: String?
    public let supportsReasoningEffort: Bool
    public let supportedReasoningEfforts: [ReasoningEffort]

    public init(
        id: String,
        ownedBy: String? = nil,
        supportsReasoningEffort: Bool,
        supportedReasoningEfforts: [ReasoningEffort]
    ) {
        self.id = id
        self.ownedBy = ownedBy
        self.supportsReasoningEffort = supportsReasoningEffort
        self.supportedReasoningEfforts = supportedReasoningEfforts
    }
}

public struct LLMConfig: Sendable, Equatable {
    public let baseURL: String
    public let model: String
    public let apiKey: String
    /// Nil omits `temperature` from the request payload so models that only support their default value work seamlessly.
    public let temperature: Double?
    /// `.auto` omits `reasoning_effort` from the request payload.
    public let reasoningEffort: ReasoningEffort
    public let customSystemPrompt: String
    public let timeoutSeconds: TimeInterval

    public init(
        baseURL: String,
        model: String,
        apiKey: String,
        temperature: Double? = nil,
        reasoningEffort: ReasoningEffort = .auto,
        customSystemPrompt: String = "",
        timeoutSeconds: TimeInterval = 30
    ) {
        self.baseURL = baseURL
        self.model = model
        self.apiKey = apiKey
        self.temperature = temperature
        self.reasoningEffort = reasoningEffort
        self.customSystemPrompt = customSystemPrompt
        self.timeoutSeconds = timeoutSeconds
    }
}

@Observable
@MainActor
final class AppSettings {
    static let shared = AppSettings()

    private let defaults: UserDefaults
    private let keychain: any APIKeyStore
    private let legacyScope: String

    private enum Keys {
        static let legacyScope = "ben.legacyCredentialScope"
        static let disabledActionIDs = "ben.disabledActionIDs"
        static let isEnabled = "ben.isEnabled"
        static let enablePasteboardFallback = "ben.enablePasteboardFallback"
        static let providerPreset = "ben.providerPreset"
        static let baseURL = "ben.baseURL"
        static let model = "ben.model"
        static let reasoningEffort = "ben.reasoningEffort"
        static let useCustomTemperature = "ben.useCustomTemperature"
        static let temperature = "ben.temperature"
        static let primaryLanguage = "ben.primaryLanguage"
        static let secondaryLanguage = "ben.secondaryLanguage"
        static let customSystemPrompt = "ben.customSystemPrompt"
        static let excludedBundleIDs = "ben.excludedBundleIDs"
        static let hasCompletedOnboarding = "ben.hasCompletedOnboarding"
        static let maxInputCharacters = "ben.maxInputCharacters"
    }

    static let defaultExcludedBundleIDs: [String] = [
        "com.1password.1password",
        "com.agilebits.onepassword7",
        "com.bitwarden.desktop",
        "com.apple.keychainaccess"
    ]

    var onEnabledChanged: ((Bool) -> Void)?

    var onActionsChanged: (() -> Void)?
    private var disabledActionIDs: Set<String> {
        didSet {
            defaults.set(disabledActionIDs.sorted(), forKey: Keys.disabledActionIDs)
            onActionsChanged?()
        }
    }

    func isActionEnabled(_ id: String) -> Bool { !disabledActionIDs.contains(id) }

    func setAction(_ id: String, enabled: Bool) {
        guard isActionEnabled(id) != enabled else { return }
        if enabled {
            disabledActionIDs.remove(id)
        } else {
            disabledActionIDs.insert(id)
        }
    }

    var enabledActions: [any SelectionAction] {
        ActionCatalog.all.filter { isActionEnabled($0.id) }
    }

    var shouldMonitorSelection: Bool { isEnabled && !enabledActions.isEmpty }

    var isEnabled: Bool {
        didSet {
            defaults.set(isEnabled, forKey: Keys.isEnabled)
            onEnabledChanged?(isEnabled)
        }
    }

    var enablePasteboardFallback: Bool {
        didSet { defaults.set(enablePasteboardFallback, forKey: Keys.enablePasteboardFallback) }
    }

    private(set) var providerPreset: LLMProviderPreset {
        didSet { defaults.set(providerPreset.rawValue, forKey: Keys.providerPreset) }
    }

    var baseURL: String {
        didSet {
            defaults.set(baseURL, forKey: Keys.baseURL)
            reloadCredential()
        }
    }

    var model: String {
        didSet { defaults.set(model, forKey: Keys.model) }
    }

    var reasoningEffort: ReasoningEffort {
        didSet { defaults.set(reasoningEffort.rawValue, forKey: Keys.reasoningEffort) }
    }

    /// Fetched model list from `/models` endpoint (session-cached for Settings & Onboarding).
    var availableModels: [LLMModelInfo] = []

    var useCustomTemperature: Bool {
        didSet { defaults.set(useCustomTemperature, forKey: Keys.useCustomTemperature) }
    }

    var temperature: Double {
        didSet { defaults.set(temperature, forKey: Keys.temperature) }
    }

    var primaryLanguage: TranslationLanguage {
        didSet { defaults.set(primaryLanguage.rawValue, forKey: Keys.primaryLanguage) }
    }

    var secondaryLanguage: TranslationLanguage {
        didSet { defaults.set(secondaryLanguage.rawValue, forKey: Keys.secondaryLanguage) }
    }

    var customSystemPrompt: String {
        didSet { defaults.set(customSystemPrompt, forKey: Keys.customSystemPrompt) }
    }

    var excludedBundleIDs: [String] {
        didSet { defaults.set(excludedBundleIDs, forKey: Keys.excludedBundleIDs) }
    }

    var hasCompletedOnboarding: Bool {
        didSet { defaults.set(hasCompletedOnboarding, forKey: Keys.hasCompletedOnboarding) }
    }

    var maxInputCharacters: Int {
        didSet { defaults.set(maxInputCharacters, forKey: Keys.maxInputCharacters) }
    }

    private var cachedAPIKey = ""
    private(set) var credentialAccount: String?

    var apiKey: String {
        get { cachedAPIKey }
        set {
            guard let credentialAccount else { return }
            do {
                try keychain.saveAPIKey(newValue, account: credentialAccount)
                if newValue != cachedAPIKey { availableModels = [] }
                cachedAPIKey = newValue
                keychainErrorMessage = nil
            } catch {
                keychainErrorMessage = error.localizedDescription
            }
        }
    }

    private func reloadCredential() {
        let scope = CredentialScope.account(provider: providerPreset, baseURL: baseURL)
        let account = scope == legacyScope ? "default_api_key" : scope
        guard account != credentialAccount else { return }
        credentialAccount = account
        availableModels = []
        keychainErrorMessage = nil
        cachedAPIKey = account.map { keychain.loadAPIKey(account: $0) } ?? ""
    }

    var keychainErrorMessage: String?

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
            } catch {
                // Ignored when running from unsigned/non-Applications path.
            }
        }
    }

    init(defaults: UserDefaults = .standard, keychain: any APIKeyStore = KeychainStore.shared) {
        self.defaults = defaults
        self.keychain = keychain
        var disabled = Set(defaults.stringArray(forKey: Keys.disabledActionIDs) ?? [])
        let oldDirections: Set<String> = ["opencc.s2t", "opencc.t2s"]
        if !disabled.isDisjoint(with: oldDirections) {
            // Keep conversion available if either direction was enabled before the merge.
            if oldDirections.isSubset(of: disabled) { disabled.insert(ConvertChineseAction().id) }
            disabled.subtract(oldDirections)
            defaults.set(disabled.sorted(), forKey: Keys.disabledActionIDs)
        }
        self.disabledActionIDs = disabled
        self.isEnabled = defaults.object(forKey: Keys.isEnabled) as? Bool ?? true
        self.enablePasteboardFallback = defaults.object(forKey: Keys.enablePasteboardFallback) as? Bool ?? true

        let presetRaw = defaults.string(forKey: Keys.providerPreset) ?? LLMProviderPreset.openAI.rawValue
        let preset = LLMProviderPreset(rawValue: presetRaw) ?? .openAI
        self.providerPreset = preset

        let existingURL = defaults.string(forKey: Keys.baseURL) ?? preset.defaultBaseURL
        // The old key has no provenance. Only reuse it for an existing matching cloud preset.
        // Custom addresses and local servers need a fresh entry; keep the legacy item intact.
        let current = CredentialScope.account(provider: preset, baseURL: existingURL)
        let standard = CredentialScope.account(provider: preset, baseURL: preset.defaultBaseURL)
        let mayReuse = preset != .custom && preset.requiresAPIKey && current == standard &&
            defaults.string(forKey: Keys.model) != nil
        let scope = defaults.string(forKey: Keys.legacyScope) ?? (mayReuse ? current ?? "" : "")
        self.legacyScope = scope
        defaults.set(scope, forKey: Keys.legacyScope)
        self.baseURL = existingURL
        self.model = defaults.string(forKey: Keys.model) ?? preset.defaultModel
        let effortRaw = defaults.string(forKey: Keys.reasoningEffort) ?? ReasoningEffort.auto.rawValue
        self.reasoningEffort = ReasoningEffort(rawValue: effortRaw) ?? .auto
        self.useCustomTemperature = defaults.object(forKey: Keys.useCustomTemperature) as? Bool ?? false
        self.temperature = defaults.object(forKey: Keys.temperature) as? Double ?? 0.2

        let primaryRaw = defaults.string(forKey: Keys.primaryLanguage) ?? TranslationLanguage.zhHans.rawValue
        self.primaryLanguage = TranslationLanguage(rawValue: primaryRaw) ?? .zhHans

        let secondaryRaw = defaults.string(forKey: Keys.secondaryLanguage) ?? TranslationLanguage.en.rawValue
        self.secondaryLanguage = TranslationLanguage(rawValue: secondaryRaw) ?? .en

        self.customSystemPrompt = defaults.string(forKey: Keys.customSystemPrompt) ?? ""
        self.excludedBundleIDs = defaults.stringArray(forKey: Keys.excludedBundleIDs) ?? Self.defaultExcludedBundleIDs
        self.hasCompletedOnboarding = defaults.bool(forKey: Keys.hasCompletedOnboarding)
        self.maxInputCharacters = defaults.object(forKey: Keys.maxInputCharacters) as? Int ?? 8000
        reloadCredential()
    }

    func swapLanguages() {
        let previous = primaryLanguage
        primaryLanguage = secondaryLanguage
        secondaryLanguage = previous
    }

    func applyPreset(_ preset: LLMProviderPreset) {
        providerPreset = preset
        availableModels = []
        if preset != .custom {
            baseURL = preset.defaultBaseURL
            model = preset.defaultModel
        } else {
            reloadCredential()
        }
    }

    /// Returns the reasoning effort options supported by the currently selected model
    /// (preferring API-reported metadata, falling back to model-family heuristics or full list).
    var reasoningEffortOptionsForCurrentModel: [ReasoningEffort] {
        let trimmedModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
        if let matched = availableModels.first(where: { $0.id == trimmedModel }) {
            return matched.supportedReasoningEfforts
        }
        return LLMClient.inferReasoningEfforts(for: trimmedModel)
    }

    func currentLLMConfig() -> LLMConfig {
        LLMConfig(
            baseURL: baseURL.trimmingCharacters(in: .whitespacesAndNewlines),
            model: model.trimmingCharacters(in: .whitespacesAndNewlines),
            apiKey: apiKey.trimmingCharacters(in: .whitespacesAndNewlines),
            temperature: useCustomTemperature ? temperature : nil,
            reasoningEffort: reasoningEffort,
            customSystemPrompt: customSystemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    var isAPIConfigured: Bool {
        let trimmedURL = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard credentialAccount != nil, !trimmedURL.isEmpty, !trimmedModel.isEmpty else { return false }
        if providerPreset.requiresAPIKey {
            return !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        return true
    }

    func isExcluded(bundleIdentifier: String?) -> Bool {
        guard let bundleIdentifier, !bundleIdentifier.isEmpty else { return false }
        return excludedBundleIDs.contains(bundleIdentifier)
    }

    func addExcludedBundleID(_ bundleID: String) {
        let trimmed = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !excludedBundleIDs.contains(trimmed) else { return }
        excludedBundleIDs.append(trimmed)
    }

    func removeExcludedBundleID(_ bundleID: String) {
        excludedBundleIDs.removeAll { $0 == bundleID }
    }
}
