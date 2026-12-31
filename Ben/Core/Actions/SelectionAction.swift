import Foundation

public enum SelectionActionExecutionMode: Sendable {
    /// Expands the Action Bar in place into a result popover (e.g., Translate, Explain, Polish).
    case inlinePopover
    /// Executes immediately and dismisses with subtle feedback (e.g., Copy, Open URL).
    case immediate
}

@MainActor
public protocol SelectionActionPresenter: AnyObject {
    func presentTranslation(for context: SelectionContext)
    func presentConversion(for context: SelectionContext)
}

/// Extensible action contract for the floating Action Bar.
/// Register each action once in ActionCatalog for both preferences and the bar.
public protocol SelectionAction: Identifiable, Sendable {
    var id: String { get }
    var title: String { get }
    var systemImage: String { get }
    var executionMode: SelectionActionExecutionMode { get }

    func isAvailable(for context: SelectionContext) -> Bool
    @MainActor func execute(for context: SelectionContext, presenter: any SelectionActionPresenter)
}

public extension SelectionAction {
    func isAvailable(for context: SelectionContext) -> Bool {
        !context.isEmpty
    }
}

public struct TranslateAction: SelectionAction {
    public let id = "translate"
    public let title = "翻译"
    public var systemImage: String {
        if #available(macOS 15.0, *) { return "translate" }
        return "globe"
    }
    public let executionMode: SelectionActionExecutionMode = .inlinePopover

    public init() {}

    @MainActor
    public func execute(for context: SelectionContext, presenter: any SelectionActionPresenter) {
        presenter.presentTranslation(for: context)
    }
}

enum ChineseScript: String, Sendable, CaseIterable {
    case traditional = "s2t"
    case simplified = "t2s"

    var source: String { self == .traditional ? "简" : "繁" }
    var target: String { self == .traditional ? "繁" : "简" }
}

struct ConvertChineseAction: SelectionAction {
    let id = "opencc"
    let title = "简繁转换"
    let systemImage = "arrow.left.arrow.right"
    let executionMode: SelectionActionExecutionMode = .inlinePopover

    func isAvailable(for context: SelectionContext) -> Bool {
        // Check for Han even in mixed text, without opening dictionaries on selection.
        context.text.unicodeScalars.contains { scalar in
            scalar.properties.isUnifiedIdeograph || scalar == "〇" ||
                (0xF900...0xFAFF).contains(scalar.value) || (0x2F800...0x2FA1F).contains(scalar.value)
        }
    }

    @MainActor
    func execute(for context: SelectionContext, presenter: any SelectionActionPresenter) {
        presenter.presentConversion(for: context)
    }
}

enum ActionCatalog {
    enum Configuration: String, Sendable { case translation = "翻译" }
    enum Processing: String, Sendable { case model = "模型", local = "本地" }

    struct Entry: Identifiable, Sendable {
        let action: any SelectionAction
        let processing: Processing
        let configuration: Configuration?
        let example: @Sendable (String) -> String
        let summary: @MainActor @Sendable (AppSettings) -> String
        var id: String { action.id }
    }

    static let entries: [Entry] = [
        Entry(action: TranslateAction(), processing: .model, configuration: .translation,
              example: { $0 == "图书馆" ? "library" : "图书馆" }) { settings in
            let first = settings.primaryLanguage.displayName
            let second = settings.secondaryLanguage.displayName
            let languages = first == second ? first : "\(first) ⇄ \(second)"
            return "\(languages) · 单次上限 \(settings.maxInputCharacters.formatted()) 个字符"
        },
        Entry(action: ConvertChineseAction(), processing: .local, configuration: nil, example: { _ in "圖書館" }) { _ in
            "选区含汉字时显示，自动判断转换方向。"
        }
    ]
    static let all = entries.map(\.action)

    static func available(_ actions: [any SelectionAction], for context: SelectionContext) -> [any SelectionAction] {
        actions.filter { $0.isAvailable(for: context) }
    }
}
