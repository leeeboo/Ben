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
    func presentConversion(for context: SelectionContext, direction: ChineseScript)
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

public enum ChineseScript: String, Sendable, CaseIterable {
    case traditional = "s2t"
    case simplified = "t2s"

    var source: String { self == .traditional ? "简" : "繁" }
    var target: String { self == .traditional ? "繁" : "简" }
}

struct ConvertChineseAction: SelectionAction {
    let direction: ChineseScript
    var id: String { "opencc." + direction.rawValue }
    var title: String { "\(direction.source)体转\(direction.target)体" }
    var systemImage: String { "character.zh" }
    let executionMode: SelectionActionExecutionMode = .inlinePopover

    @MainActor
    func execute(for context: SelectionContext, presenter: any SelectionActionPresenter) {
        presenter.presentConversion(for: context, direction: direction)
    }
}

enum ActionCatalog {
    static let all: [any SelectionAction] = [
        TranslateAction(),
        ConvertChineseAction(direction: .traditional),
        ConvertChineseAction(direction: .simplified)
    ]
}
