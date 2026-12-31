import Foundation

public enum LLMStreamEvent: Sendable, Equatable {
    case reasoning(String)
    case content(String)
}

public enum LLMClientError: LocalizedError, Sendable {
    case invalidEndpoint(String)
    case missingModel
    case httpError(statusCode: Int, message: String)
    case invalidResponse
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .invalidEndpoint(let url):
            return "API 地址无效：\(url)"
        case .missingModel:
            return "尚未配置模型名称，请先在设置中填写 Model。"
        case .httpError(let statusCode, let message):
            let hint: String
            switch statusCode {
            case 401: hint = "API Key 无效或未授权 (401)"
            case 403: hint = "访问被拒绝 (403)"
            case 404: hint = "接口路径或模型不存在 (404)"
            case 429: hint = "请求频率超限或余额不足 (429)"
            case 500...599: hint = "模型服务端异常 (\(statusCode))"
            default: hint = "请求失败 (HTTP \(statusCode))"
            }
            return message.isEmpty ? hint : "\(hint)：\(message)"
        case .invalidResponse:
            return "服务端返回了无法解析的响应格式。"
        case .cancelled:
            return "请求已取消。"
        }
    }
}

/// OpenAI-compatible Chat Completions SSE streaming client.
/// Supports OpenAI, DeepSeek (including reasoning_content), OpenRouter, Qwen, SiliconFlow, Ollama, LM Studio, etc.
public final class LLMClient: Sendable {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    /// Resolves user-supplied Base URL into a valid `/chat/completions` URL.
    public static func resolveChatCompletionsURL(from rawBaseURL: String) throws -> URL {
        let trimmed = rawBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, var components = URLComponents(string: trimmed),
              let scheme = components.scheme, (scheme == "http" || scheme == "https"),
              components.host != nil else {
            throw LLMClientError.invalidEndpoint(rawBaseURL)
        }

        var path = components.path
        while path.hasSuffix("/") {
            path.removeLast()
        }

        if path.hasSuffix("/chat/completions") {
            components.path = path
        } else if path.isEmpty {
            components.path = "/v1/chat/completions"
        } else {
            components.path = path + "/chat/completions"
        }

        guard let url = components.url else {
            throw LLMClientError.invalidEndpoint(rawBaseURL)
        }
        return url
    }

    /// Resolves user-supplied Base URL into a valid `/models` URL.
    public static func resolveModelsURL(from rawBaseURL: String) throws -> URL {
        let trimmed = rawBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, var components = URLComponents(string: trimmed),
              let scheme = components.scheme, (scheme == "http" || scheme == "https"),
              components.host != nil else {
            throw LLMClientError.invalidEndpoint(rawBaseURL)
        }

        var path = components.path
        while path.hasSuffix("/") {
            path.removeLast()
        }

        if path.hasSuffix("/chat/completions") {
            path = String(path.dropLast("/chat/completions".count))
        }

        if path.hasSuffix("/models") {
            components.path = path
        } else if path.isEmpty {
            components.path = "/v1/models"
        } else {
            components.path = path + "/models"
        }

        guard let url = components.url else {
            throw LLMClientError.invalidEndpoint(rawBaseURL)
        }
        return url
    }

    /// Fetches the available model list from an OpenAI-compatible `GET /models` endpoint.
    public func fetchModels(
        baseURL: String,
        apiKey: String,
        timeoutSeconds: TimeInterval = 15
    ) async throws -> [LLMModelInfo] {
        let url = try Self.resolveModelsURL(from: baseURL)

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeoutSeconds)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedKey.isEmpty {
            request.setValue("Bearer \(trimmedKey)", forHTTPHeaderField: "Authorization")
        }

        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw LLMClientError.invalidResponse
        }

        guard (200...299).contains(httpResponse.statusCode) else {
            let rawBody = String(data: data, encoding: .utf8) ?? ""
            let parsedMessage = Self.extractErrorMessage(from: rawBody)
            throw LLMClientError.httpError(statusCode: httpResponse.statusCode, message: parsedMessage)
        }

        return try Self.parseModelsResponse(data)
    }

    public static func parseModelsResponse(_ data: Data) throws -> [LLMModelInfo] {
        let decoder = JSONDecoder()
        let response = try decoder.decode(ModelsListResponse.self, from: data)
        let rawEntries = response.data ?? response.models ?? []

        var seen = Set<String>()
        var result: [LLMModelInfo] = []

        for entry in rawEntries {
            guard let modelID = (entry.id ?? entry.name)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !modelID.isEmpty,
                  seen.insert(modelID).inserted else {
                continue
            }

            // 1. Check explicit reasoning effort list returned by API/proxy if present.
            let apiExplicitEfforts = (entry.reasoning_effort_options ?? entry.supported_reasoning_efforts ?? entry.reasoning_efforts)
                .map { rawList -> [ReasoningEffort] in
                    var efforts: [ReasoningEffort] = [.auto]
                    for item in rawList {
                        if let parsed = ReasoningEffort(rawValue: item.lowercased()), !efforts.contains(parsed) {
                            efforts.append(parsed)
                        }
                    }
                    return efforts
                }

            // 2. Check OpenRouter-style `supported_parameters` (e.g. ["reasoning", "reasoning_effort", ...]).
            let paramsIndicateReasoning = entry.supported_parameters?.contains { param in
                let p = param.lowercased()
                return p == "reasoning" || p == "reasoning_effort" || p == "include_reasoning"
            }

            let efforts: [ReasoningEffort]
            let supportsReasoning: Bool
            if let explicit = apiExplicitEfforts, explicit.count > 1 {
                efforts = explicit
                supportsReasoning = true
            } else if paramsIndicateReasoning == true {
                efforts = inferReasoningEfforts(for: modelID)
                supportsReasoning = true
            } else if paramsIndicateReasoning == false {
                efforts = [.auto]
                supportsReasoning = false
            } else {
                efforts = inferReasoningEfforts(for: modelID)
                supportsReasoning = isLikelyReasoningModel(modelID)
            }

            result.append(
                LLMModelInfo(
                    id: modelID,
                    ownedBy: entry.owned_by,
                    supportsReasoningEffort: supportsReasoning,
                    supportedReasoningEfforts: efforts
                )
            )
        }

        return result.sorted { $0.id.localizedCaseInsensitiveCompare($1.id) == .orderedAscending }
    }

    public static func isLikelyReasoningModel(_ modelID: String) -> Bool {
        let lower = modelID.lowercased()
        let markers = [
            "o1", "o3", "o4",
            "gpt-5", "gpt-6",
            "deepseek-reasoner", "deepseek-r1",
            "qwq", "qwen3",
            "gemini-2.5", "gemini-3",
            "claude-3-7", "claude-3.7", "claude-4", "claude-sonnet-4", "claude-opus-4", "claude-opus-5", "claude-sonnet-5",
            "grok-3-mini", "grok-4",
            "thinking", "reason"
        ]
        return markers.contains { lower.contains($0) }
    }

    public static func inferReasoningEfforts(for modelID: String) -> [ReasoningEffort] {
        let lower = modelID.lowercased()
        if lower.contains("gpt-5") || lower.contains("gpt-6") {
            return [.auto, .none, .minimal, .low, .medium, .high, .xhigh]
        }
        if lower.contains("o1") || lower.contains("o3") || lower.contains("o4") {
            return [.auto, .low, .medium, .high]
        }
        if isLikelyReasoningModel(lower) {
            return [.auto, .none, .low, .medium, .high]
        }
        // Keep all standard options selectable for unknown/custom models or gateways.
        return ReasoningEffort.allCases
    }

    public func streamTranslation(
        text: String,
        targetLanguage: TranslationLanguage,
        config: LLMConfig
    ) -> AsyncThrowingStream<LLMStreamEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    guard !config.model.isEmpty else {
                        throw LLMClientError.missingModel
                    }

                    let url = try Self.resolveChatCompletionsURL(from: config.baseURL)
                    let prompts = PromptBuilder.buildTranslationPrompt(
                        text: text,
                        targetLanguage: targetLanguage,
                        customSystemPrompt: config.customSystemPrompt
                    )

                    let (bytes, _) = try await self.sendStreamingRequest(
                        url: url,
                        config: config,
                        prompts: prompts,
                        allowTemperatureFallback: config.temperature != nil
                    )

                    for try await rawLine in bytes.lines {
                        if Task.isCancelled {
                            continuation.finish()
                            return
                        }

                        let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !line.isEmpty else { continue }

                        if line.hasPrefix("data:") {
                            let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                            if payload == "[DONE]" {
                                break
                            }

                            if let events = Self.parseSSEChunk(payload) {
                                for event in events {
                                    continuation.yield(event)
                                }
                            }
                        } else if line.hasPrefix("{") {
                            // Graceful fallback if an endpoint ignores `stream: true` and returns single JSON.
                            if let events = Self.parseNonStreamingJSON(line) {
                                for event in events {
                                    continuation.yield(event)
                                }
                            }
                        }
                    }

                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }

            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    public func testConnection(config: LLMConfig) async throws -> String {
        var result = ""
        let stream = streamTranslation(text: "Hello", targetLanguage: .zhHans, config: config)
        for try await event in stream {
            if case .content(let chunk) = event {
                result += chunk
            }
        }
        let cleaned = result.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            throw LLMClientError.invalidResponse
        }
        return cleaned
    }

    // MARK: - SSE & JSON Parsing

    public static func parseSSEChunk(_ jsonString: String) -> [LLMStreamEvent]? {
        guard let data = jsonString.data(using: .utf8),
              let chunk = try? JSONDecoder().decode(ChatCompletionChunk.self, from: data) else {
            return nil
        }

        var events: [LLMStreamEvent] = []
        for choice in chunk.choices {
            if let reasoning = choice.delta?.reasoning_content ?? choice.delta?.reasoning, !reasoning.isEmpty {
                events.append(.reasoning(reasoning))
            }
            if let content = choice.delta?.content, !content.isEmpty {
                events.append(.content(content))
            }
        }
        return events
    }

    private static func parseNonStreamingJSON(_ jsonString: String) -> [LLMStreamEvent]? {
        guard let data = jsonString.data(using: .utf8),
              let chunk = try? JSONDecoder().decode(ChatCompletionChunk.self, from: data) else {
            return nil
        }

        var events: [LLMStreamEvent] = []
        for choice in chunk.choices {
            if let content = choice.message?.content, !content.isEmpty {
                events.append(.content(content))
            }
        }
        return events.isEmpty ? nil : events
    }

    private func sendStreamingRequest(
        url: URL,
        config: LLMConfig,
        prompts: PromptBuilder.PromptPair,
        allowTemperatureFallback: Bool
    ) async throws -> (URLSession.AsyncBytes, HTTPURLResponse) {
        let temperatureToSend = allowTemperatureFallback ? config.temperature : nil
        let body = ChatCompletionRequest(
            model: config.model,
            messages: [
                .init(role: "system", content: prompts.system),
                .init(role: "user", content: prompts.user)
            ],
            temperature: temperatureToSend,
            reasoning_effort: config.reasoningEffort.apiValue,
            stream: true
        )

        var request = URLRequest(url: url, timeoutInterval: config.timeoutSeconds)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        if !config.apiKey.isEmpty {
            request.setValue("Bearer \(config.apiKey)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try JSONEncoder().encode(body)

        let (bytes, response) = try await session.bytes(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw LLMClientError.invalidResponse
        }

        if !(200...299).contains(httpResponse.statusCode) {
            var errorPayload = ""
            for try await line in bytes.lines {
                errorPayload += line
                if errorPayload.count > 1024 { break }
            }
            let parsedMessage = Self.extractErrorMessage(from: errorPayload)

            // Automatically retry once without `temperature` when a model rejects custom temperature values.
            if allowTemperatureFallback,
               httpResponse.statusCode == 400,
               Self.isUnsupportedTemperatureError(parsedMessage) {
                return try await sendStreamingRequest(
                    url: url,
                    config: config,
                    prompts: prompts,
                    allowTemperatureFallback: false
                )
            }

            throw LLMClientError.httpError(statusCode: httpResponse.statusCode, message: parsedMessage)
        }

        return (bytes, httpResponse)
    }

    public static func isUnsupportedTemperatureError(_ message: String) -> Bool {
        let lowered = message.lowercased()
        guard lowered.contains("temperature") else { return false }
        return lowered.contains("unsupported") ||
            lowered.contains("does not support") ||
            lowered.contains("only the default") ||
            lowered.contains("not supported")
    }

    private static func extractErrorMessage(from rawBody: String) -> String {
        guard let data = rawBody.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(APIErrorEnvelope.self, from: data),
              let msg = decoded.error?.message, !msg.isEmpty else {
            return String(rawBody.prefix(200))
        }
        return msg
    }
}

// MARK: - Codable Wire Types

private struct ChatCompletionRequest: Encodable {
    struct Message: Encodable {
        let role: String
        let content: String
    }

    let model: String
    let messages: [Message]
    let temperature: Double?
    let reasoning_effort: String?
    let stream: Bool
}

private struct ModelsListResponse: Decodable {
    struct ModelEntry: Decodable {
        let id: String?
        let name: String?
        let owned_by: String?
        let supported_parameters: [String]?
        let reasoning_effort_options: [String]?
        let supported_reasoning_efforts: [String]?
        let reasoning_efforts: [String]?
    }

    let data: [ModelEntry]?
    let models: [ModelEntry]?
}

private struct ChatCompletionChunk: Decodable {
    struct Choice: Decodable {
        struct Delta: Decodable {
            let content: String?
            let reasoning_content: String?
            let reasoning: String?
        }

        struct Message: Decodable {
            let content: String?
        }

        let delta: Delta?
        let message: Message?
    }

    let choices: [Choice]
}

private struct APIErrorEnvelope: Decodable {
    struct APIError: Decodable {
        let message: String?
    }

    let error: APIError?
}
