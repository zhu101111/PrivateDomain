import Foundation

struct LLMStreamDelta: Sendable {
    var contentDelta: String
    var reasoningDelta: String
    var finishReason: String?

    init(contentDelta: String, reasoningDelta: String, finishReason: String? = nil) {
        self.contentDelta = contentDelta
        self.reasoningDelta = reasoningDelta
        self.finishReason = finishReason
    }
}

enum LLMClientError: LocalizedError {
    case invalidBaseURL
    case missingAPIKey
    case httpError(Int, String)
    case emptyResponse

    var errorDescription: String? {
        switch self {
        case .invalidBaseURL:
            return "API 接口地址格式无效，请在「设置 → API 连接」中检查。"
        case .missingAPIKey:
            return "尚未配置 API 密钥，请先前往「设置 → API 连接」填写。"
        case .httpError(let code, let body):
            let clipped = String(body.prefix(240))
            return "接口返回错误（HTTP \(code)）：\(clipped)"
        case .emptyResponse:
            return "模型未返回有效文本内容，请检查模型名或参数配置。"
        }
    }
}

enum LLMClient {
    private static let streamingSession: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 240
        cfg.timeoutIntervalForResource = 600
        cfg.waitsForConnectivity = true
        return URLSession(configuration: cfg)
    }()

    /// Prevents reasoning/thinking models (DeepSeek R1/Reasoner, Claude Thinking, Gemini Pro/Flash, o1/o3/etc.)
    /// from exhausting low legacy `max_tokens` (e.g. 1200) inside thinking before outputting any story text.
    static func effectiveMaxResponseTokens(for connection: APIConnection, preset: ChatPreset) -> Int {
        if preset.name == "Ping" || preset.name == "StructuredJSON" || preset.name == "Summary" {
            return preset.maxResponseTokens
        }
        let lowerModel = connection.modelName.lowercased()
        let lowerName = connection.name.lowercased()
        let isThinkingCapable = ["deepseek", "reasoner", "r1", "think", "o1", "o3", "o4", "claude", "gemini", "sonnet", "opus", "pro", "qwen", "kimi", "glm", "grok", "gpt-5"]
            .contains { lowerModel.contains($0) || lowerName.contains($0) }
        if isThinkingCapable {
            return max(preset.maxResponseTokens, 8192)
        }
        return max(preset.maxResponseTokens, 2048)
    }

    static func normalizedBaseURL(_ raw: String) -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        return trimmed
    }

    // MARK: - Fetch Available Models

    static func fetchModels(connection: APIConnection) async throws -> [String] {
        let base = normalizedBaseURL(connection.baseURL)
        guard !base.isEmpty else { throw LLMClientError.invalidBaseURL }

        switch connection.provider {
        case .openAICompatible:
            let url = try connection.chatURL(models: true)
            var req = URLRequest(url: url)
            req.timeoutInterval = 20
            if !connection.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                req.setValue("Bearer \(connection.apiKey.trimmingCharacters(in: .whitespacesAndNewlines))", forHTTPHeaderField: "Authorization")
            }
            for (k, v) in connection.customHeaders {
                req.setValue(v, forHTTPHeaderField: k)
            }
            let (data, resp) = try await URLSession.shared.data(for: req)
            try validateHTTP(resp, data: data)
            guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let list = obj["data"] as? [[String: Any]] else {
                return []
            }
            return list.compactMap { $0["id"] as? String }.sorted()

        case .anthropicClaude:
            let urlString = "\(base)/models"
            guard let url = URL(string: urlString) else { throw LLMClientError.invalidBaseURL }
            var req = URLRequest(url: url)
            req.timeoutInterval = 20
            req.setValue(connection.apiKey.trimmingCharacters(in: .whitespacesAndNewlines), forHTTPHeaderField: "x-api-key")
            req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            let (data, resp) = try await URLSession.shared.data(for: req)
            try validateHTTP(resp, data: data)
            guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let list = obj["data"] as? [[String: Any]] else {
                return ["claude-3-7-sonnet-latest", "claude-3-5-sonnet-latest", "claude-3-5-haiku-latest"]
            }
            return list.compactMap { $0["id"] as? String }.sorted()

        case .googleGemini:
            let key = connection.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty else { throw LLMClientError.missingAPIKey }
            guard let url = URL(string: "\(base)/models?key=\(key)") else { throw LLMClientError.invalidBaseURL }
            var req = URLRequest(url: url)
            req.timeoutInterval = 20
            let (data, resp) = try await URLSession.shared.data(for: req)
            try validateHTTP(resp, data: data)
            guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let list = obj["models"] as? [[String: Any]] else {
                return ["gemini-2.5-flash", "gemini-2.5-pro", "gemini-2.0-flash"]
            }
            return list.compactMap { ($0["name"] as? String)?.replacingOccurrences(of: "models/", with: "") }.sorted()
        }
    }

    // MARK: - Test Connection

    static func testConnection(_ connection: APIConnection) async throws -> String {
        let start = Date()
        let pingPreset = ChatPreset(name: "Ping", temperature: 0.2, maxResponseTokens: 32, maxContextTokens: 2048, streamResponse: false)
        let messages = [AssembledPromptMessage(role: .user, content: "Reply with OK.")]
        let reply = try await sendOnce(connection: connection, preset: pingPreset, messages: messages, imageBase64Lookup: { _ in nil })
        let elapsedMs = Int(Date().timeIntervalSince(start) * 1000)
        return "连接成功（\(elapsedMs)ms）：\(reply.contentDelta.prefix(60))"
    }

    // MARK: - Streaming & Non-Streaming Generation

    static func streamCompletion(
        connection: APIConnection,
        preset: ChatPreset,
        messages: [AssembledPromptMessage],
        imageBase64Lookup: @escaping @Sendable (String) -> String?
    ) -> AsyncThrowingStream<LLMStreamDelta, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    if !preset.streamResponse {
                        let single = try await sendOnce(
                            connection: connection,
                            preset: preset,
                            messages: messages,
                            imageBase64Lookup: imageBase64Lookup
                        )
                        continuation.yield(single)
                        continuation.finish()
                        return
                    }

                    let startAt = Date()
                    let effMaxTokens = effectiveMaxResponseTokens(for: connection, preset: preset)
                    AppLogStore.shared.log(
                        .llm,
                        "发起流式请求 · \(connection.name) (\(connection.modelName))",
                        detail: "provider=\(connection.provider.rawValue) · msgs=\(messages.count) · max_tokens=\(effMaxTokens) (预设:\(preset.maxResponseTokens)) · temp=\(String(format: "%.2f", preset.temperature))"
                    )

                    let request = try buildRequest(
                        connection: connection,
                        preset: preset,
                        messages: messages,
                        stream: true,
                        forceJSONObject: false,
                        imageBase64Lookup: imageBase64Lookup
                    )

                    let (bytes, response) = try await streamingSession.bytes(for: request)
                    if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                        var errorBody = ""
                        for try await line in bytes.lines {
                            errorBody += line + "\n"
                            if errorBody.count > 512 { break }
                        }
                        AppLogStore.shared.log(
                            .llm,
                            level: .error,
                            "HTTP \(http.statusCode) · \(connection.name)",
                            detail: String(errorBody.prefix(320))
                        )
                        throw LLMClientError.httpError(http.statusCode, errorBody)
                    }

                    var emittedAny = false
                    var totalContentChars = 0
                    var totalReasoningChars = 0
                    var lastFinishReason: String? = nil

                    for try await rawLine in bytes.lines {
                        if Task.isCancelled { break }
                        let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !line.isEmpty else { continue }

                        if line.hasPrefix("data:") {
                            let payload = String(line.dropFirst(5)).trimmingCharacters(in: .whitespacesAndNewlines)
                            if payload == "[DONE]" { break }
                            if let delta = parseSSEPayload(payload, provider: connection.provider) {
                                if let fr = delta.finishReason, !fr.isEmpty {
                                    lastFinishReason = fr
                                }
                                if !delta.contentDelta.isEmpty || !delta.reasoningDelta.isEmpty || delta.finishReason != nil {
                                    if !delta.contentDelta.isEmpty || !delta.reasoningDelta.isEmpty {
                                        emittedAny = true
                                        totalContentChars += delta.contentDelta.count
                                        totalReasoningChars += delta.reasoningDelta.count
                                    }
                                    continuation.yield(delta)
                                }
                            }
                        } else if line.hasPrefix("{") {
                            // Some reverse proxies return plain JSON even when stream=true
                            if let delta = parseSingleJSONResponse(Data(line.utf8), provider: connection.provider),
                               (!delta.contentDelta.isEmpty || !delta.reasoningDelta.isEmpty) {
                                if let fr = delta.finishReason, !fr.isEmpty {
                                    lastFinishReason = fr
                                }
                                emittedAny = true
                                totalContentChars += delta.contentDelta.count
                                totalReasoningChars += delta.reasoningDelta.count
                                continuation.yield(delta)
                            }
                        }
                    }

                    let elapsedSec = String(format: "%.1f", Date().timeIntervalSince(startAt))
                    let isTruncated = (lastFinishReason?.lowercased() == "length" || lastFinishReason?.lowercased() == "max_tokens")
                    let emptyVisibleWarning = (totalContentChars == 0 && totalReasoningChars > 0)
                    AppLogStore.shared.log(
                        .llm,
                        level: (isTruncated || emptyVisibleWarning) ? .warning : .info,
                        "流式结束 · \(connection.modelName) (\(elapsedSec)s)",
                        detail: "finish_reason=\(lastFinishReason ?? "unknown") · 正文=\(totalContentChars)字 · 思考=\(totalReasoningChars)字 · max_tokens=\(effMaxTokens)"
                    )

                    if !emittedAny && !Task.isCancelled {
                        throw LLMClientError.emptyResponse
                    }
                    continuation.finish()
                } catch {
                    if !Task.isCancelled {
                        AppLogStore.shared.log(
                            .llm,
                            level: .error,
                            "请求中断 · \(connection.modelName)",
                            detail: error.localizedDescription
                        )
                    }
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    static func sendOnce(
        connection: APIConnection,
        preset: ChatPreset,
        messages: [AssembledPromptMessage],
        imageBase64Lookup: (String) -> String?
    ) async throws -> LLMStreamDelta {
        let request = try buildRequest(
            connection: connection,
            preset: preset,
            messages: messages,
            stream: false,
            forceJSONObject: false,
            imageBase64Lookup: imageBase64Lookup
        )
        let (data, response) = try await streamingSession.data(for: request)
        try validateHTTP(response, data: data)
        if let parsed = parseSingleJSONResponse(data, provider: connection.provider) {
            return parsed
        }
        throw LLMClientError.emptyResponse
    }

    /// Sends a structured JSON-mode request (OpenAI `response_format: json_object` with automatic non-JSON-mode fallback on 400,
    /// Gemini `responseMimeType: application/json`, Claude strict JSON prompt) and returns the raw JSON text.
    static func sendStructuredJSON(
        connection: APIConnection,
        systemPrompt: String,
        userPrompt: String,
        maxTokens: Int = 800
    ) async throws -> String {
        let jsonPreset = ChatPreset(
            name: "StructuredJSON",
            temperature: 0.2,
            topP: 0.9,
            maxResponseTokens: maxTokens,
            maxContextTokens: 16384,
            streamResponse: false
        )
        let messages = [
            AssembledPromptMessage(role: .system, content: systemPrompt),
            AssembledPromptMessage(role: .user, content: userPrompt)
        ]

        do {
            let req = try buildRequest(
                connection: connection,
                preset: jsonPreset,
                messages: messages,
                stream: false,
                forceJSONObject: true,
                imageBase64Lookup: { _ in nil }
            )
            let (data, response) = try await URLSession.shared.data(for: req)
            try validateHTTP(response, data: data)
            if let parsed = parseSingleJSONResponse(data, provider: connection.provider), !parsed.contentDelta.isEmpty {
                return extractJSONObjectString(from: parsed.contentDelta)
            }
            throw LLMClientError.emptyResponse
        } catch LLMClientError.httpError(let code, _) where code == 400 {
            // Fallback for older proxies that reject response_format
            let fallbackReq = try buildRequest(
                connection: connection,
                preset: jsonPreset,
                messages: messages,
                stream: false,
                forceJSONObject: false,
                imageBase64Lookup: { _ in nil }
            )
            let (data, response) = try await URLSession.shared.data(for: fallbackReq)
            try validateHTTP(response, data: data)
            if let parsed = parseSingleJSONResponse(data, provider: connection.provider), !parsed.contentDelta.isEmpty {
                return extractJSONObjectString(from: parsed.contentDelta)
            }
            throw LLMClientError.emptyResponse
        }
    }

    static func extractJSONObjectString(from raw: String) -> String {
        let cleaned = RegexEngine.extractThinking(from: raw).visibleContent.trimmingCharacters(in: .whitespacesAndNewlines)
        if let start = cleaned.firstIndex(of: "{"), let end = cleaned.lastIndex(of: "}"), start <= end {
            return String(cleaned[start...end])
        }
        return cleaned
    }

    // MARK: - Message Normalization (Strict Alternation & Single System Safety)

    /// Consolidates system prompts to a single leading block and merges consecutive same-role dialogue turns.
    /// Ensures DeepSeek, Claude, Gemini, and OpenAI-compatible proxies preserve the entire conversation context.
    static func normalizeMessages(
        _ messages: [AssembledPromptMessage],
        ensureLeadingUserTurn: Bool
    ) -> (systemPrompt: String, dialogue: [AssembledPromptMessage]) {
        var systemParts: [String] = []
        var dialogue: [AssembledPromptMessage] = []

        for msg in messages {
            let trimmed = msg.content.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty && msg.imageFileNames.isEmpty {
                continue
            }
            if msg.role == .system {
                systemParts.append(trimmed)
                continue
            }

            if var last = dialogue.last, last.role == msg.role {
                let mergedText = [last.content, msg.content]
                    .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                    .joined(separator: "\n\n")
                last.content = mergedText
                last.imageFileNames.append(contentsOf: msg.imageFileNames)
                dialogue[dialogue.count - 1] = last
            } else {
                dialogue.append(msg)
            }
        }

        if ensureLeadingUserTurn, let first = dialogue.first, first.role == .assistant {
            dialogue.insert(AssembledPromptMessage(role: .user, content: "[剧情开始]"), at: 0)
        }

        if dialogue.isEmpty {
            dialogue.append(AssembledPromptMessage(role: .user, content: "请开始。"))
        }

        return (systemParts.joined(separator: "\n\n"), dialogue)
    }

    // MARK: - Request Builders

    static func buildRequest(
        connection: APIConnection,
        preset: ChatPreset,
        messages: [AssembledPromptMessage],
        stream: Bool,
        forceJSONObject: Bool = false,
        imageBase64Lookup: (String) -> String?
    ) throws -> URLRequest {
        let base = normalizedBaseURL(connection.baseURL)
        guard !base.isEmpty else { throw LLMClientError.invalidBaseURL }
        let trimmedKey = connection.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)

        switch connection.provider {
        case .openAICompatible:
            let url = try connection.chatURL()
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.timeoutInterval = 120
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            if !trimmedKey.isEmpty {
                req.setValue("Bearer \(trimmedKey)", forHTTPHeaderField: "Authorization")
            }
            for (k, v) in connection.customHeaders {
                req.setValue(v, forHTTPHeaderField: k)
            }

            // Consolidate system prompt and merge consecutive turns for maximum proxy/DeepSeek/Claude-via-OpenAI compatibility
            let normalized = normalizeMessages(messages, ensureLeadingUserTurn: true)
            var apiMessages: [[String: Any]] = []
            if !normalized.systemPrompt.isEmpty {
                apiMessages.append(["role": "system", "content": normalized.systemPrompt])
            }
            for msg in normalized.dialogue {
                if connection.supportsVision && !msg.imageFileNames.isEmpty {
                    var parts: [[String: Any]] = []
                    if !msg.content.isEmpty {
                        parts.append(["type": "text", "text": msg.content])
                    }
                    for imgName in msg.imageFileNames {
                        if let b64 = imageBase64Lookup(imgName) {
                            parts.append([
                                "type": "image_url",
                                "image_url": ["url": "data:image/jpeg;base64,\(b64)"]
                            ])
                        }
                    }
                    apiMessages.append(["role": msg.role.rawValue, "content": parts])
                } else {
                    apiMessages.append(["role": msg.role.rawValue, "content": msg.content])
                }
            }

            let resolvedMaxTokens = effectiveMaxResponseTokens(for: connection, preset: preset)
            var body: [String: Any] = [
                "model": connection.resolvedModel(connection.modelName),
                "messages": apiMessages,
                "temperature": preset.temperature,
                "top_p": preset.topP,
                "max_tokens": resolvedMaxTokens,
                "stream": stream
            ]
            if connection.isOfficialDeepSeek {
                switch connection.modelName.trimmingCharacters(in: .whitespacesAndNewlines) {
                case "deepseek-chat": body["thinking"] = ["type": "disabled"]
                case "deepseek-reasoner": body["thinking"] = ["type": "enabled"]
                default: break
                }
            }
            if preset.frequencyPenalty != 0 { body["frequency_penalty"] = preset.frequencyPenalty }
            if preset.presencePenalty != 0 { body["presence_penalty"] = preset.presencePenalty }
            if forceJSONObject && !stream {
                body["response_format"] = ["type": "json_object"]
            }
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
            return req

        case .anthropicClaude:
            guard !trimmedKey.isEmpty else { throw LLMClientError.missingAPIKey }
            let endpoint = base.hasSuffix("/messages") ? base : "\(base)/messages"
            guard let url = URL(string: endpoint) else { throw LLMClientError.invalidBaseURL }
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.timeoutInterval = 120
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue(trimmedKey, forHTTPHeaderField: "x-api-key")
            req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")

            let normalized = normalizeMessages(messages, ensureLeadingUserTurn: true)
            var convo: [[String: Any]] = []
            for msg in normalized.dialogue {
                let roleStr = (msg.role == .user) ? "user" : "assistant"
                if connection.supportsVision && !msg.imageFileNames.isEmpty {
                    var blocks: [[String: Any]] = []
                    for imgName in msg.imageFileNames {
                        if let b64 = imageBase64Lookup(imgName) {
                            blocks.append([
                                "type": "image",
                                "source": [
                                    "type": "base64",
                                    "media_type": "image/jpeg",
                                    "data": b64
                                ]
                            ])
                        }
                    }
                    if !msg.content.isEmpty {
                        blocks.append(["type": "text", "text": msg.content])
                    }
                    convo.append(["role": roleStr, "content": blocks])
                } else {
                    convo.append(["role": roleStr, "content": msg.content])
                }
            }

            let resolvedMaxTokens = effectiveMaxResponseTokens(for: connection, preset: preset)
            var body: [String: Any] = [
                "model": connection.modelName,
                "max_tokens": resolvedMaxTokens,
                "temperature": min(1.0, max(0.0, preset.temperature)),
                "messages": convo,
                "stream": stream
            ]
            if !normalized.systemPrompt.isEmpty {
                body["system"] = normalized.systemPrompt
            }
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
            return req

        case .googleGemini:
            guard !trimmedKey.isEmpty else { throw LLMClientError.missingAPIKey }
            let action = stream ? "streamGenerateContent?alt=sse&key=\(trimmedKey)" : "generateContent?key=\(trimmedKey)"
            let cleanModel = connection.modelName.replacingOccurrences(of: "models/", with: "")
            guard let url = URL(string: "\(base)/models/\(cleanModel):\(action)") else {
                throw LLMClientError.invalidBaseURL
            }
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.timeoutInterval = 120
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")

            let normalized = normalizeMessages(messages, ensureLeadingUserTurn: true)
            var contents: [[String: Any]] = []
            for msg in normalized.dialogue {
                let roleStr = (msg.role == .user) ? "user" : "model"
                var parts: [[String: Any]] = []
                if !msg.content.isEmpty {
                    parts.append(["text": msg.content])
                }
                if connection.supportsVision {
                    for imgName in msg.imageFileNames {
                        if let b64 = imageBase64Lookup(imgName) {
                            parts.append([
                                "inline_data": [
                                    "mime_type": "image/jpeg",
                                    "data": b64
                                ]
                            ])
                        }
                    }
                }
                if !parts.isEmpty {
                    contents.append(["role": roleStr, "parts": parts])
                }
            }

            let resolvedMaxTokens = effectiveMaxResponseTokens(for: connection, preset: preset)
            var genConfig: [String: Any] = [
                "temperature": preset.temperature,
                "topP": preset.topP,
                "maxOutputTokens": resolvedMaxTokens
            ]
            if forceJSONObject && !stream {
                genConfig["responseMimeType"] = "application/json"
            }
            var body: [String: Any] = [
                "contents": contents,
                "generationConfig": genConfig
            ]
            if !normalized.systemPrompt.isEmpty {
                body["system_instruction"] = [
                    "parts": [["text": normalized.systemPrompt]]
                ]
            }
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
            return req
        }
    }

    // MARK: - Response Parsers

    private static func parseSSEPayload(_ jsonString: String, provider: APIProviderType) -> LLMStreamDelta? {
        guard let data = jsonString.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        switch provider {
        case .openAICompatible:
            guard let choices = obj["choices"] as? [[String: Any]], let first = choices.first else { return nil }
            let finishReason = first["finish_reason"] as? String
            if let delta = first["delta"] as? [String: Any] {
                let content = (delta["content"] as? String) ?? ""
                let reasoning = (delta["reasoning_content"] as? String)
                    ?? (delta["reasoning"] as? String)
                    ?? ""
                return LLMStreamDelta(contentDelta: content, reasoningDelta: reasoning, finishReason: finishReason)
            }
            if let message = first["message"] as? [String: Any] {
                return LLMStreamDelta(
                    contentDelta: (message["content"] as? String) ?? "",
                    reasoningDelta: (message["reasoning_content"] as? String) ?? "",
                    finishReason: finishReason
                )
            }
            if let fr = finishReason, !fr.isEmpty {
                return LLMStreamDelta(contentDelta: "", reasoningDelta: "", finishReason: fr)
            }
            return nil

        case .anthropicClaude:
            if let delta = obj["delta"] as? [String: Any] {
                let stopReason = delta["stop_reason"] as? String
                let type = (delta["type"] as? String) ?? ""
                if type == "thinking_delta", let t = delta["thinking"] as? String {
                    return LLMStreamDelta(contentDelta: "", reasoningDelta: t, finishReason: stopReason)
                }
                if let text = delta["text"] as? String {
                    return LLMStreamDelta(contentDelta: text, reasoningDelta: "", finishReason: stopReason)
                }
                if let sr = stopReason, !sr.isEmpty {
                    return LLMStreamDelta(contentDelta: "", reasoningDelta: "", finishReason: sr)
                }
            }
            return nil

        case .googleGemini:
            guard let candidates = obj["candidates"] as? [[String: Any]], let first = candidates.first else { return nil }
            let finishReason = first["finishReason"] as? String
            if let content = first["content"] as? [String: Any],
               let parts = content["parts"] as? [[String: Any]] {
                var visible = ""
                var reasoning = ""
                for p in parts {
                    guard let txt = p["text"] as? String else { continue }
                    if (p["thought"] as? Bool) == true {
                        reasoning += txt
                    } else {
                        visible += txt
                    }
                }
                return LLMStreamDelta(contentDelta: visible, reasoningDelta: reasoning, finishReason: finishReason)
            }
            if let fr = finishReason, !fr.isEmpty {
                return LLMStreamDelta(contentDelta: "", reasoningDelta: "", finishReason: fr)
            }
            return nil
        }
    }

    private static func parseSingleJSONResponse(_ data: Data, provider: APIProviderType) -> LLMStreamDelta? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        switch provider {
        case .openAICompatible:
            if let choices = obj["choices"] as? [[String: Any]],
               let msg = choices.first?["message"] as? [String: Any] {
                return LLMStreamDelta(
                    contentDelta: (msg["content"] as? String) ?? "",
                    reasoningDelta: (msg["reasoning_content"] as? String) ?? ""
                )
            }
            return nil
        case .anthropicClaude:
            if let contentArr = obj["content"] as? [[String: Any]] {
                var textOut = ""
                var thinkOut = ""
                for item in contentArr {
                    if let t = item["thinking"] as? String { thinkOut += t }
                    if let txt = item["text"] as? String { textOut += txt }
                }
                return LLMStreamDelta(contentDelta: textOut, reasoningDelta: thinkOut)
            }
            return nil
        case .googleGemini:
            if let candidates = obj["candidates"] as? [[String: Any]],
               let content = candidates.first?["content"] as? [String: Any],
               let parts = content["parts"] as? [[String: Any]] {
                let text = parts.compactMap { $0["text"] as? String }.joined()
                return LLMStreamDelta(contentDelta: text, reasoningDelta: "")
            }
            return nil
        }
    }

    private static func validateHTTP(_ response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else { return }
        guard (200...299).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? "Unknown error"
            throw LLMClientError.httpError(http.statusCode, body)
        }
    }
}
