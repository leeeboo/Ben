import CoreGraphics
import XCTest
@testable import Ben

final class BenCoreTests: XCTestCase {
    // MARK: - PanelPositioner

    func testPositionerPlacesCenteredAboveMouseCursor() {
        let visible = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let panelSize = CGSize(width: 90, height: 36)

        let origin = PanelPositioner.computeOrigin(
            anchorPoint: CGPoint(x: 560, y: 410),
            preferredSide: .above,
            panelSize: panelSize,
            visibleFrame: visible,
            pointerDistance: 15.5,
            edgePadding: 12
        )

        // x = round(560 - 45) = 515; y = round(410 + 15.5) = 426
        XCTAssertEqual(origin.x, 515)
        XCTAssertEqual(origin.y, 426)
    }

    func testPositionerRespectsBelowSideForDownwardDrag() {
        let visible = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let panelSize = CGSize(width: 100, height: 40)

        let origin = PanelPositioner.computeOrigin(
            anchorPoint: CGPoint(x: 560, y: 410),
            preferredSide: .below,
            panelSize: panelSize,
            visibleFrame: visible,
            pointerDistance: 15.5,
            edgePadding: 12
        )

        // y = round(410 - 15.5 - 40) = 355
        XCTAssertEqual(origin.x, 510)
        XCTAssertEqual(origin.y, 355)
    }

    func testPositionerFlipsBelowNearTopEdge() {
        let visible = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let panelSize = CGSize(width: 100, height: 40)

        let origin = PanelPositioner.computeOrigin(
            anchorPoint: CGPoint(x: 560, y: 875),
            preferredSide: .above,
            panelSize: panelSize,
            visibleFrame: visible,
            pointerDistance: 15.5,
            edgePadding: 12
        )

        // Should flip below mouse: round(875 - 15.5 - 40) = 820
        XCTAssertEqual(origin.y, 820)
    }

    func testPositionerClampsHorizontallyOnSecondaryMonitor() {
        let visible = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
        let panelSize = CGSize(width: 376, height: 200)

        let leftOrigin = PanelPositioner.computeOrigin(
            anchorPoint: CGPoint(x: -1910, y: 500),
            preferredSide: .above,
            panelSize: panelSize,
            visibleFrame: visible,
            pointerDistance: 15.5,
            edgePadding: 12
        )
        XCTAssertEqual(leftOrigin.x, -1908)

        let rightOrigin = PanelPositioner.computeOrigin(
            anchorPoint: CGPoint(x: -5, y: 500),
            preferredSide: .above,
            panelSize: panelSize,
            visibleFrame: visible,
            pointerDistance: 15.5,
            edgePadding: 12
        )
        XCTAssertEqual(rightOrigin.x, -12 - 376)
    }

    // MARK: - Coordinate Conversion

    @MainActor
    func testQuartzToAppKitRectConversion() {
        // Primary screen 1000pt tall. Quartz rect at top=100, height=20 -> bottom at 120 from top -> AppKit y = 880.
        let quartz = CGRect(x: 200, y: 100, width: 150, height: 20)
        let appKit = AXTextExtractor.quartzToAppKitRect(quartz, primaryScreenHeight: 1000)
        XCTAssertEqual(appKit, CGRect(x: 200, y: 880, width: 150, height: 20))
    }

    // MARK: - LanguageDetector

    func testLanguageDetectionResolvesAutoBidirectionalTarget() {
        let enResult = LanguageDetector.detectAndResolveTarget(
            for: "Non-activating panels prevent focus stealing on macOS.",
            primary: .zhHans,
            secondary: .en
        )
        XCTAssertEqual(enResult.targetLanguage, .zhHans)

        let zhResult = LanguageDetector.detectAndResolveTarget(
            for: "在任意位置选中文字后自动弹出翻译条",
            primary: .zhHans,
            secondary: .en
        )
        XCTAssertEqual(zhResult.targetLanguage, .en)
    }

    // MARK: - LLMClient URL & SSE Parsing

    func testResolveChatCompletionsURLVariants() throws {
        XCTAssertEqual(
            try LLMClient.resolveChatCompletionsURL(from: "https://api.openai.com/v1").absoluteString,
            "https://api.openai.com/v1/chat/completions"
        )
        XCTAssertEqual(
            try LLMClient.resolveChatCompletionsURL(from: "https://api.deepseek.com/v1/").absoluteString,
            "https://api.deepseek.com/v1/chat/completions"
        )
        XCTAssertEqual(
            try LLMClient.resolveChatCompletionsURL(from: "http://localhost:11434").absoluteString,
            "http://localhost:11434/v1/chat/completions"
        )
        XCTAssertEqual(
            try LLMClient.resolveChatCompletionsURL(from: "https://example.com/custom/chat/completions").absoluteString,
            "https://example.com/custom/chat/completions"
        )
        XCTAssertThrowsError(try LLMClient.resolveChatCompletionsURL(from: "not-a-url"))
    }

    func testParseSSEChunkHandlesContentAndReasoning() {
        let reasoningJSON = #"{"choices":[{"delta":{"reasoning_content":"Thinking..."}}]}"#
        XCTAssertEqual(LLMClient.parseSSEChunk(reasoningJSON), [.reasoning("Thinking...")])

        let contentJSON = #"{"choices":[{"delta":{"content":"你好"}}]}"#
        XCTAssertEqual(LLMClient.parseSSEChunk(contentJSON), [.content("你好")])

        let combinedJSON = #"{"choices":[{"delta":{"reasoning":"step1","content":"世界"}}]}"#
        XCTAssertEqual(LLMClient.parseSSEChunk(combinedJSON), [.reasoning("step1"), .content("世界")])
    }

    func testUnsupportedTemperatureErrorDetection() {
        XCTAssertTrue(
            LLMClient.isUnsupportedTemperatureError(
                "Unsupported value: 'temperature' does not support 0.2 with this model. Only the default (1) value is supported."
            )
        )
        XCTAssertFalse(LLMClient.isUnsupportedTemperatureError("Invalid API key"))
    }

    func testResolveModelsURLVariants() throws {
        XCTAssertEqual(
            try LLMClient.resolveModelsURL(from: "https://api.openai.com/v1").absoluteString,
            "https://api.openai.com/v1/models"
        )
        XCTAssertEqual(
            try LLMClient.resolveModelsURL(from: "https://api.openai.com/v1/chat/completions").absoluteString,
            "https://api.openai.com/v1/models"
        )
        XCTAssertEqual(
            try LLMClient.resolveModelsURL(from: "http://localhost:11434").absoluteString,
            "http://localhost:11434/v1/models"
        )
        XCTAssertThrowsError(try LLMClient.resolveModelsURL(from: "bad-url"))
    }

    func testParseModelsResponseSupportsStandardAndReasoningMetadata() throws {
        let json = """
        {
          "data": [
            { "id": "gpt-6.3-astra", "owned_by": "openai" },
            { "id": "gpt-4o-mini", "owned_by": "openai", "supported_parameters": ["temperature", "max_tokens"] },
            { "id": "custom-reasoner", "reasoning_effort_options": ["low", "high"] },
            { "id": "gpt-6.3-astra", "owned_by": "openai" }
          ]
        }
        """
        let models = try LLMClient.parseModelsResponse(Data(json.utf8))
        XCTAssertEqual(models.map(\.id), ["custom-reasoner", "gpt-4o-mini", "gpt-6.3-astra"])

        let custom = try XCTUnwrap(models.first { $0.id == "custom-reasoner" })
        XCTAssertTrue(custom.supportsReasoningEffort)
        XCTAssertEqual(custom.supportedReasoningEfforts, [.auto, .low, .high])

        let mini = try XCTUnwrap(models.first { $0.id == "gpt-4o-mini" })
        XCTAssertFalse(mini.supportsReasoningEffort)
        XCTAssertEqual(mini.supportedReasoningEfforts, [.auto])

        let astra = try XCTUnwrap(models.first { $0.id == "gpt-6.3-astra" })
        XCTAssertTrue(astra.supportsReasoningEffort)
        XCTAssertTrue(astra.supportedReasoningEfforts.contains(.none))
        XCTAssertTrue(astra.supportedReasoningEfforts.contains(.xhigh))
    }

    // MARK: - PromptBuilder

    func testPromptBuilderCustomPlaceholderReplacement() {
        let pair = PromptBuilder.buildTranslationPrompt(
            text: "Hello",
            targetLanguage: .ja,
            customSystemPrompt: "Translate strictly into {{target_language}}."
        )
        XCTAssertEqual(pair.system, "Translate strictly into Japanese.")
        XCTAssertEqual(pair.user, "Hello")
    }
}
