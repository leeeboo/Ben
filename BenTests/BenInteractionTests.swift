import AppKit
import SwiftUI
import XCTest
@testable import Ben

private final class MemoryKeychain: APIKeyStore {
    var values = ["default_api_key": "original"]
    func saveAPIKey(_ apiKey: String, account: String) throws { values[account] = apiKey }
    func loadAPIKey(account: String) -> String { values[account] ?? "" }
}

private struct TestAction: SelectionAction {
    var id = "another-action"
    let title = "Test"
    let systemImage = "doc"
    let executionMode: SelectionActionExecutionMode
    let handler: @MainActor @Sendable (SelectionContext) -> Void

    @MainActor func execute(for context: SelectionContext, presenter: any SelectionActionPresenter) {
        handler(context)
    }
}

@MainActor
final class BenInteractionTests: XCTestCase {
    func testAppAndMenuIconsAreBundled() throws {
        let bundle = Bundle.main
        XCTAssertEqual(bundle.object(forInfoDictionaryKey: "CFBundleIconName") as? String, "AppIcon")
        let url = try XCTUnwrap(bundle.url(forResource: "AppIcon", withExtension: "icns"))
        let appIcon = try XCTUnwrap(NSImage(contentsOf: url))
        XCTAssertTrue(appIcon.isValid)

        let menuIcon = try XCTUnwrap(NSImage(named: "MenuBarIcon"))
        XCTAssertTrue(menuIcon.isTemplate)
        XCTAssertEqual(menuIcon.size, NSSize(width: 18, height: 18))
    }

    private func settingsFixture() -> (AppSettings, UserDefaults, MemoryKeychain) {
        let name = "BenTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defaults.set("example-model", forKey: "ben.model")
        let store = MemoryKeychain()
        addTeardownBlock { UserDefaults(suiteName: name)?.removePersistentDomain(forName: name) }
        return (AppSettings(defaults: defaults, keychain: store), defaults, store)
    }

    func testLanguageSwapPersistsAndChangesTranslationDirection() {
        let (settings, defaults, store) = settingsFixture()
        settings.swapLanguages()
        let restored = AppSettings(defaults: defaults, keychain: store)
        XCTAssertEqual(restored.primaryLanguage, .en)
        XCTAssertEqual(restored.secondaryLanguage, .zhHans)
        let target = LanguageDetector.detectAndResolveTarget(
            for: "The weather is beautiful today.",
            primary: restored.primaryLanguage, secondary: restored.secondaryLanguage
        )
        XCTAssertEqual(target.targetLanguage, .zhHans)
        restored.swapLanguages()
        XCTAssertEqual(restored.primaryLanguage, .zhHans)
        XCTAssertEqual(restored.secondaryLanguage, .en)
    }

    func testModelPickerReusesCacheAndRefreshDoesNotChangeSelection() async {
        let (settings, _, _) = settingsFixture()
        let loader = ModelListLoader()
        let item = LLMModelInfo(id: "other", supportsReasoningEffort: false, supportedReasoningEfforts: [.auto])
        var requests = 0
        for refresh in [false, false, true] {
            await loader.load(settings: settings, refresh: refresh) { _, _ in
                requests += 1
                return [item]
            }
        }
        XCTAssertEqual(requests, 2)
        XCTAssertEqual(settings.availableModels, [item])
        XCTAssertEqual(settings.model, "example-model")
        XCTAssertNil(loader.error)
        XCTAssertFalse(loader.loading)
    }

    func testRefreshFailureAndEmptyResponseKeepLastUsableModels() async {
        let (settings, _, _) = settingsFixture()
        let loader = ModelListLoader()
        let item = LLMModelInfo(id: "cached", supportsReasoningEffort: false, supportedReasoningEfforts: [.auto])
        settings.availableModels = [item]
        await loader.load(settings: settings, refresh: true) { _, _ in
            throw LLMClientError.httpError(statusCode: 503, message: "raw server response")
        }
        XCTAssertTrue(loader.error?.contains("503") == true)
        XCTAssertFalse(loader.error?.contains("raw server response") == true)
        XCTAssertEqual(settings.availableModels, [item])
        await loader.load(settings: settings, refresh: true) { _, _ in [] }
        XCTAssertNotNil(loader.error)
        XCTAssertEqual(settings.availableModels, [item])
        XCTAssertEqual(settings.model, "example-model")
    }

    func testModelListIgnoresPreviousCredentialsAndSupportsLocalServices() async {
        let (settings, _, _) = settingsFixture()
        let loader = ModelListLoader()
        let item = LLMModelInfo(id: "private", supportsReasoningEffort: false, supportedReasoningEfforts: [.auto])
        await loader.load(settings: settings, refresh: false) { _, _ in
            settings.apiKey = "another"
            return [item]
        }
        XCTAssertTrue(settings.availableModels.isEmpty)
        settings.apiKey = ""
        await loader.load(settings: settings, refresh: false) { _, _ in
            XCTFail("Missing required credential")
            return []
        }
        XCTAssertNotNil(loader.error)
        settings.applyPreset(.ollama)
        await loader.load(settings: settings, refresh: false) { url, key in
            XCTAssertEqual(url, LLMProviderPreset.ollama.defaultBaseURL)
            XCTAssertTrue(key.isEmpty)
            return [item]
        }
        XCTAssertNil(loader.error)
        XCTAssertEqual(settings.availableModels, [item])
    }

    func testUpdatingKeyInvalidatesModelListOnlyOnChange() {
        let (settings, _, _) = settingsFixture()
        let item = LLMModelInfo(id: "test", supportsReasoningEffort: false, supportedReasoningEfforts: [.auto])
        settings.availableModels = [item]
        settings.apiKey = "original"
        XCTAssertEqual(settings.availableModels, [item])
        settings.apiKey = "new"
        XCTAssertTrue(settings.availableModels.isEmpty)
        settings.availableModels = [item]
        settings.apiKey = ""
        XCTAssertTrue(settings.availableModels.isEmpty)
        XCTAssertFalse(settings.isAPIConfigured)
    }

    func testCredentialIsolationAndLegacyBindingAcrossLaunch() {
        let (settings, defaults, store) = settingsFixture()
        XCTAssertEqual(settings.currentLLMConfig().apiKey, "original")
        settings.applyPreset(.deepSeek)
        XCTAssertEqual(settings.apiKey, "")
        XCTAssertFalse(settings.isAPIConfigured)
        settings.apiKey = "second"
        let relaunched = AppSettings(defaults: defaults, keychain: store)
        XCTAssertEqual(relaunched.apiKey, "second")
        relaunched.applyPreset(.ollama)
        XCTAssertTrue(relaunched.isAPIConfigured)
        XCTAssertEqual(relaunched.currentLLMConfig().apiKey, "")
        relaunched.applyPreset(.openAI)
        XCTAssertEqual(relaunched.apiKey, "original")
        relaunched.applyPreset(.custom)
        XCTAssertEqual(relaunched.apiKey, "")
    }

    func testCustomEndpointDoesNotInheritUnscopedLegacyKey() {
        let (_, defaults, store) = settingsFixture()
        defaults.removeObject(forKey: "ben.legacyCredentialScope")
        defaults.set("https://other.example/v1", forKey: "ben.baseURL")
        let settings = AppSettings(defaults: defaults, keychain: store)
        XCTAssertEqual(settings.apiKey, "")
        settings.applyPreset(.openAI)
        XCTAssertEqual(settings.apiKey, "")
        XCTAssertEqual(store.values["default_api_key"], "original")
    }

    func testEndpointIsolation() {
        let (settings, _, _) = settingsFixture()
        settings.baseURL = "https://API.OPENAI.COM/v1/"
        XCTAssertEqual(settings.apiKey, "original")
        for url in ["http://api.openai.com/v1", "https://api.openai.com:444/v1",
                    "https://api.openai.com/b", "https://example.net/v1", "https://api.openai.com@other.test/v1", "bad"] {
            settings.baseURL = url
            XCTAssertEqual(settings.currentLLMConfig().apiKey, "")
            XCTAssertFalse(settings.isAPIConfigured)
        }
        settings.baseURL = LLMProviderPreset.openAI.defaultBaseURL
        XCTAssertEqual(settings.apiKey, "original")
    }

    private func context(_ text: String) -> SelectionContext {
        SelectionContext(text: text, selectionBounds: nil, anchorPoint: .zero,
                         sourceBundleIdentifier: nil, sourceAppName: nil, extractionMethod: .accessibility)
    }

    func testCoexistencePlacesActionBarOppositeOrBeyondPopClip() {
        let screen = CGRect(x: 0, y: 0, width: 800, height: 600)
        let size = CGSize(width: 86, height: 37)
        for y: CGFloat in [20, 300, 580] {
            for side: PreferredPopupSide in [.above, .below] {
                let sample = SelectionContext(text: "test", selectionBounds: nil, anchorPoint: CGPoint(x: 400, y: y),
                                              preferredSide: side, sourceBundleIdentifier: nil, sourceAppName: nil,
                                              extractionMethod: .accessibility)
                let normal = PanelPositioner.popupOrigin(for: sample, panelSize: size, visibleFrame: screen, sharingPointer: false)
                let shared = PanelPositioner.popupOrigin(for: sample, panelSize: size, visibleFrame: screen, sharingPointer: true)
                XCTAssertGreaterThan(abs(normal.y - shared.y), size.height)
                XCTAssertTrue(screen.contains(CGRect(origin: shared, size: size)))
            }
        }
    }

    func testPinnedTranslationSurvivesSelectionAndClosesOnEscape() {
        let model = OverlayViewModel(settings: settingsFixture().0)
        let controller = OverlayController(viewModel: model)
        model.showActionBar(for: context("first"))
        model.mode = .translation
        model.translatedText = "一"
        model.togglePin()
        controller.handleDismiss(.outsideClick)
        controller.handleDismiss(.appSwitched)
        controller.showActionBar(for: context("second"))
        XCTAssertTrue(model.isPinned)
        XCTAssertEqual(model.context?.text, "first")
        XCTAssertEqual(model.translatedText, "一")
        controller.handleDismiss(.keyPress(isEscape: true))
        XCTAssertEqual(model.mode, .hidden)
        XCTAssertNil(model.context)
        controller.showActionBar(for: context("second"))
        XCTAssertEqual(model.context?.text, "second")
        model.close()
    }

    func testFeatureNavigationAndDirectModelLink() {
        let navigation = SettingsNavigation()
        XCTAssertEqual(SettingsPage.allCases, [.actions, .exclusions, .model, .general])
        XCTAssertEqual(navigation.screen, .page(.actions))
        XCTAssertEqual(ActionCatalog.entries.compactMap(\.configuration), [.translation])
        XCTAssertEqual(ActionCatalog.entries.map(\.processing), [.model, .local])
        navigation.sample = .english
        navigation.open(.detail(.translation))
        XCTAssertEqual(navigation.screen.sidebar, .actions)
        navigation.open(.page(.model))
        XCTAssertEqual(navigation.previousTitle, "翻译")
        navigation.back()
        XCTAssertEqual(navigation.screen, .detail(.translation))
        navigation.back()
        XCTAssertEqual(navigation.screen, .page(.actions))
        XCTAssertEqual(navigation.sample, .english)
        navigation.open(.detail(.translation))
        navigation.select(.model)
        XCTAssertNil(navigation.previousTitle)
        navigation.back()
        XCTAssertEqual(navigation.screen, .page(.model))
    }

    func testPreviewUsesSelectionRulesWithoutNeedingCredentials() {
        let (settings, _, _) = settingsFixture()
        settings.apiKey = ""
        let model = OverlayViewModel(settings: settings)
        for translation in [true, false] {
            settings.setAction("translate", enabled: translation)
            for conversion in [true, false] {
                settings.setAction("opencc", enabled: conversion)
                for sample in SelectionSample.allCases {
                    let live = model.availableActions(for: context(sample.text))
                    XCTAssertEqual(sample.actions(in: settings).map(\.id), live.map(\.id))
                }
                XCTAssertEqual(SelectionSample.english.actions(in: settings).count, translation ? 1 : 0)
            }
        }
        XCTAssertFalse(settings.isAPIConfigured)
        XCTAssertEqual(model.requestNumber, 0)
    }

    func testSidebarSeparatesPausedEmptyAndNoPermission() {
        let (settings, _, _) = settingsFixture()
        XCTAssertEqual(SelectionStatus(settings: settings, trusted: true), .active)
        XCTAssertEqual(SelectionStatus(settings: settings, trusted: false), .needsPermission)
        settings.isEnabled = false
        XCTAssertEqual(SelectionStatus(settings: settings, trusted: true), .paused)
        for action in ActionCatalog.all { settings.setAction(action.id, enabled: false) }
        XCTAssertEqual(SelectionStatus(settings: settings, trusted: true), .empty)
        settings.setAction("opencc", enabled: true)
        XCTAssertEqual(SelectionStatus(settings: settings, trusted: true), .paused)
        settings.isEnabled = true
        XCTAssertEqual(settings.enabledActions.map(\.id), ["opencc"])
    }

    func testAllActionCombinationsPersistAndControlMonitoring() {
        let (settings, defaults, store) = settingsFixture()
        let catalog = ActionCatalog.all
        XCTAssertEqual(catalog.map(\.id), ["translate", "opencc"])
        XCTAssertEqual(settings.enabledActions.count, 2)
        var notifications = 0
        settings.onActionsChanged = { notifications += 1 }
        for mask in 0..<(1 << catalog.count) {
            let expected = catalog.enumerated().compactMap { index, action in
                mask & (1 << index) != 0 ? action.id : nil
            }
            for action in catalog {
                settings.setAction(action.id, enabled: expected.contains(action.id))
            }
            let restored = AppSettings(defaults: defaults, keychain: store)
            XCTAssertEqual(restored.enabledActions.map(\.id), expected)
            XCTAssertEqual(restored.shouldMonitorSelection, mask != 0)
            let model = OverlayViewModel(settings: restored)
            model.showActionBar(for: context("测试"))
            XCTAssertEqual(model.actions.map(\.id), expected)
            XCTAssertEqual(model.mode, mask == 0 ? .hidden : .actionBar)
            if mask == 0 { XCTAssertNil(model.context) }
            restored.isEnabled = false
            XCTAssertFalse(restored.shouldMonitorSelection)
            XCTAssertEqual(restored.enabledActions.map(\.id), expected)
            restored.isEnabled = true
            XCTAssertEqual(restored.shouldMonitorSelection, mask != 0)
        }
        XCTAssertGreaterThan(notifications, 0)
    }

    func testLegacyConversionTogglesMergeAndStayDisabledIfBothWereOff() {
        let (_, defaults, store) = settingsFixture()
        for old in [[], ["opencc.s2t"], ["opencc.t2s"], ["opencc.t2s", "opencc.s2t"]] {
            defaults.set(old + ["translate", "unknown"], forKey: "ben.disabledActionIDs")
            let settings = AppSettings(defaults: defaults, keychain: store)
            XCTAssertEqual(settings.enabledActions.map(\.id), old.count == 2 ? [] : ["opencc"])
            XCTAssertEqual(settings.shouldMonitorSelection, old.count < 2)
            XCTAssertFalse(settings.isActionEnabled("unknown"))
            settings.setAction("opencc", enabled: true)
            XCTAssertEqual(AppSettings(defaults: defaults, keychain: store).enabledActions.map(\.id), ["opencc"])
        }
    }

    func testConversionVisibilityDependsOnHanInSelection() {
        let (settings, _, _) = settingsFixture()
        let model = OverlayViewModel(settings: settings)
        for text in ["Hello", "42.0 🐝", "「」，。！？", "こんにちは", "한글", "Bonjour 🌎"] {
            XCTAssertEqual(model.availableActions(for: context(text)).map(\.id), ["translate"], text)
        }
        for text in ["中文", "繁體", "a single 字 in a long sentence", "𠀋", "車", "〇"] {
            XCTAssertEqual(model.availableActions(for: context(text)).map(\.id), ["translate", "opencc"], text)
        }
        model.showActionBar(for: context("library"))
        model.executeAction(ConvertChineseAction())
        XCTAssertEqual(model.requestNumber, 0)
        settings.setAction("translate", enabled: false)
        model.showActionBar(for: context("文字"))
        XCTAssertEqual(model.mode, .actionBar)
        model.showActionBar(for: context("library"))
        XCTAssertEqual(model.mode, .hidden)
        XCTAssertNil(model.context)
    }

    func testAutomaticDirectionUsesOpenCCForShortAndMixedSelections() async throws {
        let cases: [(String, String, ChineseScript?)] = [
            ("书", "書", .traditional), ("書", "书", .simplified),
            ("理发师发现，头发已经长了。", "理髮師發現，頭髮已經長了。", .traditional),
            ("  Ben 2.0 · 圖書館\n📚 ", "  Ben 2.0 · 图书馆\n📚 ", .simplified),
            ("简体字與书", "簡體字與書", .traditional), ("簡體字与書", "简体字与书", .simplified),
            ("书與", "書與", .traditional), ("中文", "中文", nil)
        ]
        for (input, expected, target) in cases {
            let converted = try await ChineseConverter.shared.convertAutomatically(input)
            XCTAssertEqual(converted.target, target, input)
            XCTAssertEqual(converted.text, expected, input)
        }
    }

    func testDisabledActionsCannotRunFromOldButtons() {
        let (settings, _, _) = settingsFixture()
        let model = OverlayViewModel(settings: settings)
        model.showActionBar(for: context("头发"))
        for action in ActionCatalog.all {
            settings.setAction(action.id, enabled: false)
            model.executeAction(action)
            XCTAssertEqual(model.requestNumber, 0)
        }
        XCTAssertFalse(settings.shouldMonitorSelection)
        model.close()
    }

    func testOpenCCUsesPhrasesAndPreservesFormattingInBothDirections() async throws {
        let simplified = "  头发发展，干杯！皇后在后来发现了软件。\nBen 🐝\t\0图书馆  "
        let traditional = "  頭髮發展，乾杯！皇后在後來發現了軟件。\nBen 🐝\t\0圖書館  "
        let converted = try await ChineseConverter.shared.convert(simplified, to: .traditional)
        let reversed = try await ChineseConverter.shared.convert(traditional, to: .simplified)
        XCTAssertEqual(converted, traditional)
        XCTAssertEqual(reversed, simplified)
    }

    func testOfflineCardDoesNotNeedCredentialsOrTruncateOrTrimCopy() async throws {
        let (settings, _, _) = settingsFixture()
        settings.apiKey = ""
        settings.model = ""
        settings.maxInputCharacters = 1000
        settings.setAction("translate", enabled: false)
        let model = OverlayViewModel(settings: settings)
        let text = String(repeating: "  頭髮與發展 📚\n", count: 140)
        let result = String(repeating: "  头发与发展 📚\n", count: 140)
        model.showActionBar(for: context(text))
        model.executeAction(ConvertChineseAction())
        for _ in 0..<150 where model.isStreaming { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(model.mode, .conversion(.simplified))
        XCTAssertNil(model.errorMessage)
        XCTAssertTrue(model.canCopy)
        XCTAssertFalse(model.wasTruncated)
        XCTAssertEqual(model.translatedText, result)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally(); model.close() }
        model.copyTranslation(to: board)
        XCTAssertEqual(board.string(forType: .string), result)
        model.switchTargetLanguage(.en)
        XCTAssertEqual(model.mode, .conversion(.simplified))
    }

    func testCancelledConversionCannotReopenOrReplaceAnotherSelection() async throws {
        let model = OverlayViewModel(settings: settingsFixture().0)
        model.showActionBar(for: context("图书馆"))
        model.executeAction(ConvertChineseAction())
        model.close()
        model.showActionBar(for: context("第二次"))
        try await Task.sleep(for: .milliseconds(60))
        XCTAssertEqual(model.mode, .actionBar)
        XCTAssertEqual(model.context?.text, "第二次")
        XCTAssertEqual(model.translatedText, "")
        XCTAssertFalse(model.isStreaming)
    }

    func testAdditionalActionsFitWithinSingleRowUsingOverflow() {
        let actions = (0..<6).map { index in
            TestAction(id: "test-\(index)", executionMode: .immediate) { _ in }
        }
        let host = NSHostingController(rootView: ActionBarView(actions: actions) { _ in })
        let wide = host.sizeThatFits(in: CGSize(width: 800, height: 44))
        let narrow = host.sizeThatFits(in: CGSize(width: 245, height: 44))
        XCTAssertGreaterThan(wide.width, 300)
        XCTAssertGreaterThan(narrow.width, 140)
        XCTAssertLessThanOrEqual(narrow.width, 245)
        XCTAssertEqual(narrow.height, wide.height)
    }

    func testMultipleActionsFitOneRowAndCollapseToOne() async throws {
        let (settings, _, _) = settingsFixture()
        let model = OverlayViewModel(settings: settings)
        let controller = OverlayController(viewModel: model)
        defer { model.close() }
        controller.showActionBar(for: context("测试"))
        let full = controller.panelFrame.size
        XCTAssertGreaterThan(full.width, 140)
        XCTAssertLessThan(full.width, 200)
        XCTAssertLessThan(full.height, 40)
        controller.showActionBar(for: context("Hello"))
        XCTAssertLessThan(controller.panelFrame.width, 105)
        XCTAssertEqual(controller.panelFrame.height, full.height)
        model.close()
        settings.setAction("translate", enabled: false)
        try await Task.sleep(for: .milliseconds(50))
        controller.showActionBar(for: context("測試"))
        XCTAssertTrue(controller.isVisible)
        XCTAssertLessThan(controller.panelFrame.width, 105)
        XCTAssertEqual(controller.panelFrame.height, full.height)
        controller.showActionBar(for: context("123"))
        XCTAssertFalse(controller.isVisible)
    }

    func testOpenCCResourcesAndNoticesAreBundled() throws {
        let bundle = Bundle.main
        for direction in ChineseScript.allCases {
            let url = try XCTUnwrap(bundle.url(forResource: direction.rawValue, withExtension: "json", subdirectory: "OpenCC"))
            let json = try String(contentsOf: url, encoding: .utf8)
            for match in json.matches(of: /"file"\s*:\s*"([^"]+\.ocd2)"/) {
                XCTAssertTrue(FileManager.default.fileExists(atPath: url.deletingLastPathComponent().appendingPathComponent(String(match.1)).path))
            }
        }
        let url = try XCTUnwrap(bundle.url(forResource: "THIRD_PARTY_NOTICES", withExtension: "txt"))
        let notices = try String(contentsOf: url, encoding: .utf8)
        for phrase in ["OpenCC", "Apache License", "END OF TERMS AND CONDITIONS", "MARISA", "Darts-clone", "RapidJSON", "UNICODE LICENSE"] {
            XCTAssertTrue(notices.contains(phrase))
        }
    }

    func testDispatchDoesNotDependOnIdentifier() {
        var received = ""
        let action = TestAction(executionMode: .immediate) { received = $0.text }
        let model = OverlayViewModel(settings: settingsFixture().0, actions: [action])
        model.showActionBar(for: context("input"))
        model.executeAction(action)
        XCTAssertEqual(received, "input")
        XCTAssertEqual(model.mode, .hidden)
        model.showActionBar(for: context(" "))
        XCTAssertEqual(model.mode, .hidden)
    }

    func testTranslateActionUsesPresenter() {
        let (settings, _, _) = settingsFixture()
        settings.apiKey = ""
        let model = OverlayViewModel(settings: settings)
        model.showActionBar(for: context("Hello"))
        model.executeAction(TranslateAction())
        XCTAssertEqual(model.mode, .translation)
        XCTAssertEqual(model.sourceText, "Hello")
        XCTAssertNotNil(model.errorMessage)
    }

    func testCardFollowsTextThenStopsGrowingAndKeepsItsAnchor() async throws {
        let (settings, _, _) = settingsFixture()
        settings.apiKey = ""
        let model = OverlayViewModel(settings: settings)
        let controller = OverlayController(viewModel: model)
        defer { model.close() }
        let screen = try XCTUnwrap(NSScreen.main).visibleFrame
        let anchor = CGPoint(x: screen.midX, y: screen.maxY - 100)
        let selection = SelectionContext(text: "The weather is beautiful today.", selectionBounds: nil,
                                         anchorPoint: anchor, preferredSide: .below, sourceBundleIdentifier: nil,
                                         sourceAppName: nil, extractionMethod: .accessibility)
        controller.showActionBar(for: selection)
        XCTAssertLessThan(controller.panelFrame.width, 120)
        model.executeAction(TranslateAction())
        model.errorMessage = nil
        model.translatedText = "今天天气真好。"
        try await Task.sleep(for: .milliseconds(90))
        let short = controller.panelFrame
        XCTAssertEqual(short.width, 332)
        XCTAssertLessThan(short.height, 150)
        XCTAssertGreaterThan(short.height, 100)
        model.toggleSource()
        try await Task.sleep(for: .milliseconds(90))
        let expanded = controller.panelFrame
        XCTAssertGreaterThan(expanded.height, short.height)
        XCTAssertEqual(expanded.maxY, short.maxY)
        model.translatedText = String(repeating: "第一行，第二行。\n", count: 150)
        model.onStreamLayoutRequested?()
        try await Task.sleep(for: .milliseconds(120))
        let long = controller.panelFrame
        XCTAssertGreaterThan(long.height, expanded.height)
        XCTAssertLessThanOrEqual(long.height, 500)
        XCTAssertTrue(screen.contains(long))
        model.onStreamLayoutRequested?()
        model.close()
        try await Task.sleep(for: .milliseconds(85))
        XCTAssertFalse(controller.isVisible)
    }

    func testResizeKeepsMovedCardHeaderOnItsDisplay() {
        let screen = CGRect(x: -1200, y: -400, width: 1200, height: 800)
        let old = CGRect(x: -600, y: 25, width: 332, height: 125)
        let size = CGSize(width: 332, height: 350)
        let origin = PanelPositioner.resizedCardOrigin(previous: old, newSize: size, anchor: .zero,
                                                        visible: screen, moved: true)
        XCTAssertEqual(origin.x, old.minX)
        XCTAssertEqual(origin.y + size.height, old.maxY)
        let above = PanelPositioner.resizedCardOrigin(previous: old, newSize: size, anchor: .zero,
                                                       visible: screen, moved: false)
        XCTAssertEqual(above.y, old.minY)
        let outside = old.offsetBy(dx: 420, dy: -300)
        let clamped = PanelPositioner.resizedCardOrigin(previous: outside, newSize: size, anchor: .zero,
                                                         visible: screen, moved: true)
        XCTAssertTrue(screen.insetBy(dx: 12, dy: 12).contains(CGRect(origin: clamped, size: size)))
    }

    func testPartialTranslationAndCopyFeedbackBelongToOneRequest() {
        let (settings, _, _) = settingsFixture()
        settings.apiKey = ""
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let model = OverlayViewModel(settings: settings)
        model.showActionBar(for: context("Example"))
        model.executeAction(TranslateAction())
        model.errorMessage = nil
        model.isStreaming = true
        model.translatedText = "示例"
        XCTAssertFalse(model.canCopy)
        model.stopStreaming()
        XCTAssertTrue(model.stoppedWithPartialResult)
        XCTAssertTrue(model.canCopy)
        model.copyTranslation(to: board)
        XCTAssertEqual(board.string(forType: .string), "示例")
        XCTAssertTrue(model.showCopiedFeedback)
        let number = model.requestNumber
        model.switchTargetLanguage(model.targetLanguage)
        XCTAssertEqual(number, model.requestNumber)
        model.retryTranslation()
        XCTAssertFalse(model.stoppedWithPartialResult)
        XCTAssertFalse(model.showCopiedFeedback)
        XCTAssertFalse(model.canCopy)
        XCTAssertEqual(number + 1, model.requestNumber)
    }

    func testStoppingBeforeFirstTokenKeepsRetryAndHidesCopy() {
        let model = OverlayViewModel(settings: settingsFixture().0)
        model.showActionBar(for: context("Hello"))
        model.mode = .translation
        model.isStreaming = true
        model.isReasoning = true
        model.stopStreaming()
        XCTAssertEqual(model.mode, .translation)
        XCTAssertNotNil(model.context)
        XCTAssertFalse(model.isReasoning)
        XCTAssertFalse(model.canCopy)
        XCTAssertFalse(model.stoppedWithPartialResult)
    }

    func testFallbackRestoresMultipleTypesOnlyAfterOneCopy() async {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.clearContents()
        board.setString("prior", forType: .string)
        board.setData(Data([1,2,3]), forType: .png)
        let output = await PasteboardFallback().copyText(on: board, maxFetchPolls: 2, isCurrent: { true }) {
            board.clearContents()
            board.setString("selected", forType: .string)
        }
        XCTAssertEqual(output, "selected")
        XCTAssertEqual(board.string(forType: .string), "prior")
        XCTAssertEqual(board.data(forType: .png), Data([1,2,3]))
    }

    func testFallbackNeverRestoresOverNewerCopy() async {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.clearContents()
        board.setString("prior", forType: .string)
        let output = await PasteboardFallback().copyText(on: board, maxFetchPolls: 2, isCurrent: { true }) {
            for value in ["selected", "newer"] {
                board.clearContents()
                board.setString(value, forType: .string)
            }
        }
        XCTAssertNil(output)
        XCTAssertEqual(board.string(forType: .string), "newer")
    }

    func testCancelledFallbackLeavesUserCopyUntouched() async {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.clearContents()
        board.setString("prior", forType: .string)
        let task = Task {
            await PasteboardFallback().copyText(on: board, maxFetchPolls: 2, isCurrent: { true }) {
                board.clearContents()
                board.setString("user", forType: .string)
                withUnsafeCurrentTask { $0?.cancel() }
            }
        }
        let output = await task.value
        XCTAssertNil(output)
        XCTAssertEqual(board.string(forType: .string), "user")
    }

    func testFallbackTimeoutDoesNotRewriteClipboard() async {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.clearContents()
        board.setString("prior", forType: .string)
        let before = board.changeCount
        let result = await PasteboardFallback().copyText(on: board, maxFetchPolls: 1, isCurrent: { true }) {}
        XCTAssertNil(result)
        XCTAssertEqual(board.changeCount, before)
    }
}
