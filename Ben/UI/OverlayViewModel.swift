import AppKit
import Foundation
import Observation

@Observable
@MainActor
final class OverlayViewModel: SelectionActionPresenter {
    enum Mode: Equatable {
        case hidden
        case actionBar
        case translation
    }

    var mode: Mode = .hidden
    var context: SelectionContext?

    // Translation state
    var sourceText: String = ""
    var wasTruncated: Bool = false
    var detectedSourceLabel: String = "自动检测"
    var targetLanguage: TranslationLanguage = .zhHans
    var translatedText: String = ""
    var isReasoning: Bool = false
    var isStreaming: Bool = false
    var errorMessage: String?
    var isPinned: Bool = false
    var isSourceExpanded: Bool = false
    var showCopiedFeedback: Bool = false
    private(set) var stoppedWithPartialResult = false
    private(set) var requestNumber = 0
    private(set) var isShortSource = true
    var cardWidth: CGFloat { isShortSource ? 332 : 392 }
    var canCopy: Bool {
        !isStreaming && errorMessage == nil && !translatedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    let actions: [any SelectionAction]

    private let llmClient = LLMClient()
    private let settings: AppSettings
    private var streamingTask: Task<Void, Never>?
    private var copiedFeedbackTask: Task<Void, Never>?

    var onOpenSettings: (() -> Void)?
    var onLayoutChangeRequested: (() -> Void)?
    var onStreamLayoutRequested: (() -> Void)?
    var onDismissPanel: (() -> Void)?

    init(settings: AppSettings = .shared, actions: [any SelectionAction] = [TranslateAction()]) {
        self.actions = actions
        self.settings = settings
    }

    func availableActions(for context: SelectionContext) -> [any SelectionAction] {
        actions.filter { $0.isAvailable(for: context) }
    }

    func showActionBar(for context: SelectionContext) {
        guard !isPinned, !availableActions(for: context).isEmpty else { return }
        cancelStreaming()
        resetCopyFeedback()
        self.context = context
        self.isPinned = false
        self.isSourceExpanded = false
        self.errorMessage = nil
        self.translatedText = ""
        self.isReasoning = false
        self.mode = .actionBar
        onLayoutChangeRequested?()
    }

    func executeAction(_ action: any SelectionAction) {
        guard mode == .actionBar, let context, action.isAvailable(for: context) else { return }
        action.execute(for: context, presenter: self)
        if action.executionMode == .immediate { close() }
    }

    func presentTranslation(for context: SelectionContext) {
        startTranslation(for: context)
    }

    func startTranslation(for context: SelectionContext, overrideTargetLanguage: TranslationLanguage? = nil) {
        cancelStreaming()

        resetCopyFeedback()
        requestNumber += 1
        stoppedWithPartialResult = false
        let raw = context.trimmedText
        let limit = max(500, settings.maxInputCharacters)
        if raw.count > limit {
            sourceText = String(raw.prefix(limit))
            wasTruncated = true
        } else {
            sourceText = raw
            wasTruncated = false
        }

        isShortSource = sourceText.count <= 54 && !sourceText.contains("\n")
        let detection = LanguageDetector.detectAndResolveTarget(
            for: sourceText,
            primary: settings.primaryLanguage,
            secondary: settings.secondaryLanguage
        )
        detectedSourceLabel = detection.detectedSourceLabel
        targetLanguage = overrideTargetLanguage ?? detection.targetLanguage

        translatedText = ""
        errorMessage = nil
        isReasoning = false
        isStreaming = false
        mode = .translation

        guard settings.isAPIConfigured else {
            errorMessage = "请先在设置中配置大语言模型 API Key 和模型名称。"
            onLayoutChangeRequested?()
            return
        }

        let config = settings.currentLLMConfig()
        let textToTranslate = sourceText
        let target = targetLanguage

        isStreaming = true
        onLayoutChangeRequested?()
        streamingTask = Task { [weak self] in
            guard let self, !Task.isCancelled else { return }
            defer {
                if !Task.isCancelled { self.onLayoutChangeRequested?() }
            }
            do {
                let stream = self.llmClient.streamTranslation(
                    text: textToTranslate,
                    targetLanguage: target,
                    config: config
                )
                for try await event in stream {
                    guard !Task.isCancelled else { return }
                    switch event {
                    case .reasoning:
                        if self.translatedText.isEmpty {
                            self.isReasoning = true
                        }
                    case .content(let chunk):
                        self.isReasoning = false
                        self.translatedText += chunk
                        self.onStreamLayoutRequested?()
                    }
                }
                if !Task.isCancelled {
                    self.isReasoning = false
                    self.isStreaming = false
                    if self.translatedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        self.errorMessage = "模型未返回有效译文，请重试或检查模型配置。"
                    }
                }
            } catch {
                if !Task.isCancelled {
                    self.isReasoning = false
                    self.isStreaming = false
                    self.errorMessage = error.localizedDescription
                }
            }
        }
    }

    func switchTargetLanguage(_ newTarget: TranslationLanguage) {
        guard let context, newTarget != targetLanguage else { return }
        startTranslation(for: context, overrideTargetLanguage: newTarget)
    }

    func retryTranslation() {
        guard let context else { return }
        startTranslation(for: context, overrideTargetLanguage: targetLanguage)
    }

    func toggleSource() {
        isSourceExpanded.toggle()
        onLayoutChangeRequested?()
    }

    func stopStreaming() {
        guard isStreaming else { return }
        cancelStreaming()
        stoppedWithPartialResult = !translatedText.isEmpty
        onLayoutChangeRequested?()
    }

    func copyTranslation(to pasteboard: NSPasteboard = .general) {
        guard canCopy else { return }
        let text = translatedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        pasteboard.clearContents()
        guard pasteboard.setString(text, forType: .string) else { return }

        showCopiedFeedback = true
        copiedFeedbackTask?.cancel()
        copiedFeedbackTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            self?.showCopiedFeedback = false
        }
    }

    func togglePin() {
        isPinned.toggle()
    }

    func close() {
        cancelStreaming()
        resetCopyFeedback()
        mode = .hidden
        context = nil
        sourceText = ""
        translatedText = ""
        isPinned = false
        onDismissPanel?()
    }

    private func resetCopyFeedback() {
        copiedFeedbackTask?.cancel()
        copiedFeedbackTask = nil
        showCopiedFeedback = false
    }

    private func cancelStreaming() {
        streamingTask?.cancel()
        streamingTask = nil
        isStreaming = false
        isReasoning = false
    }
}
