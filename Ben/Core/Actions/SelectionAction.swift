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
}

/// Extensible action contract for the floating Action Bar.
/// MVP ships with `TranslateAction`; future text actions can be added by conforming to this protocol.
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
