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
    case webPage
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
        case .webPage:
            return "接口返回了网页。请核对 API 路径或检查是否跳转到了登录页。使用完整请求地址时，请填到 /v1/chat/completions 或 /v1/responses。"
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
        let isThinkingCapable = ["deepseek", "reasoner", "r1", "think", "o1", "o3", "o4", "claude", "gemini", "sonnet", "opus", "pro", "qwen", "kimi", "glm", "grok", "gpt-5", "gpt-6", "codex"]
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
            func load(_ candidate: APIConnection) async throws -> Data {
                let url = try candidate.modelsURL()
                var req = URLRequest(url: url)
                req.timeoutInterval = 20
                if !candidate.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    req.setValue("Bearer \(candidate.apiKey.trimmingCharacters(in: .whitespacesAndNewlines))", forHTTPHeaderField: "Authorization")
                }
                for (k, v) in candidate.customHeaders { req.setValue(v, forHTTPHeaderField: k) }
                let (data, resp) = try await URLSession.shared.data(for: req)
                try validateHTTP(resp, data: data)
                return data
            }
            let data: Data
            do {
                data = try await load(connection)
            } catch LLMClientError.httpError(let code, _) where code == 404 && connection.v1BaseURL != nil {
                var versioned = connection
                versioned.baseURL = connection.v1BaseURL!
                data = try await load(versioned)
            }
            return parseModelIDs(data)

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
        // A reasoning model can consume the entire old 32-token cap before it says OK.
        let pingPreset = ChatPreset(name: "Ping", temperature: 0.2, maxResponseTokens: 1024, maxContextTokens: 2048, streamResponse: false)
        let messages = [AssembledPromptMessage(role: .user, content: "Reply with OK.")]
        let reply = try await sendOnce(connection: connection, preset: pingPreset, messages: messages, imageBase64Lookup: { _ in nil })
        let elapsedMs = Int(Date().timeIntervalSince(start) * 1000)
        guard !reply.contentDelta.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw LLMClientError.emptyResponse
        }
        return "连接成功（\(elapsedMs)ms）：\(reply.contentDelta.prefix(60))"
    }

    static func parseModelIDs(_ data: Data) -> [String] {
        guard let root = try? JSONSerialization.jsonObject(with: data) else { return [] }
        func records(_ value: Any) -> [Any] {
            if let list = value as? [Any] { return list }
            guard let object = value as? [String: Any] else { return [] }
            for key in ["data", "models", "items", "results", "result"] where object[key] != nil {
                let nested = records(object[key]!)
                if !nested.isEmpty { return nested }
            }
            return []
        }
        let ids = records(root).compactMap { item -> String? in
            if let string = item as? String { return string }
            guard let object = item as? [String: Any] else { return nil }
            return ["id", "model", "model_name", "name", "title"].compactMap { object[$0] as? String }
                .first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        }
        return Array(Set(ids.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })).sorted()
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

                    let stream = try await withEndpointFallback(connection) { candidate in
                        let request = try buildRequest(
                            connection: candidate, preset: preset, messages: messages,
                            stream: true, imageBase64Lookup: imageBase64Lookup
                        )
                        let result = try await streamingSession.bytes(for: request)
                        if let http = result.1 as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                            var errorBody = ""
                            for try await line in result.0.lines {
                                errorBody += line + "\n"
                                if errorBody.count > 512 { break }
                            }
                            throw LLMClientError.httpError(http.statusCode, errorBody)
                        }
                        return result
                    }
                    var emittedAny = false
                    var totalContentChars = 0
                    var totalReasoningChars = 0
                    var lastFinishReason: String? = nil

                    func emit(_ delta: LLMStreamDelta) {
                        if let reason = delta.finishReason { lastFinishReason = reason }
                        if !delta.contentDelta.isEmpty || !delta.reasoningDelta.isEmpty {
                            emittedAny = true
                            totalContentChars += delta.contentDelta.count
                            totalReasoningChars += delta.reasoningDelta.count
                        }
                        continuation.yield(delta)
                    }
                    // A relay can ignore stream=true and return a complete, multiline document.
                    var buffered = ""
                    var isSSE = false
                    for try await rawLine in stream.0.lines {
                        try Task.checkCancellation()
                        let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !line.isEmpty else { continue }
                        if !isSSE && !emittedAny && buffered.isEmpty {
                            try checkFirstLine(line)
                        }
                        if line.hasPrefix("data:") {
                            isSSE = true
                            let payload = String(line.dropFirst(5)).trimmingCharacters(in: .whitespacesAndNewlines)
                            if payload == "[DONE]" { break }
                            if let delta = parseSSEPayload(payload, provider: connection.provider) { emit(delta) }
                        } else if !isSSE && !["event:", "id:", "retry:", ":"].contains(where: { line.hasPrefix($0) }) {
                            if buffered.isEmpty, (line.hasPrefix("{") && line.hasSuffix("}")) || line.hasPrefix("\"") {
                                if let delta = parseSingleJSONResponse(Data(line.utf8), provider: connection.provider) { emit(delta) }
                            } else {
                                buffered += rawLine + "\n"
                            }
                        }
                    }
                    if !isSSE, !emittedAny, !buffered.isEmpty,
                       let delta = parseSingleJSONResponse(Data(buffered.utf8), provider: connection.provider) {
                        emit(delta)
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

    // Only a missing route justifies replaying a request. Stop on auth, quota,
    // cancellation, network and decoding failures, even on a fallback route.
    static func withEndpointFallback<T>(
        _ connection: APIConnection, perform: (APIConnection) async throws -> T
    ) async throws -> T {
        var routes = [connection]
        var next = 0
        while true {
            try Task.checkCancellation()
            let candidate = routes[next]
            do {
                return try await perform(candidate)
            } catch LLMClientError.httpError(let code, let body) {
                guard connection.provider == .openAICompatible, !connection.exactChatEndpoint,
                      [404, 405, 501].contains(code), !body.lowercased().contains("model_not_found") else {
                    throw LLMClientError.httpError(code, body)
                }
                if next == 0 {
                    if code == 404, let v1 = connection.v1BaseURL {
                        var versioned = connection
                        versioned.baseURL = v1
                        routes.append(versioned)
                    }
                    if connection.openAIProtocol == .automatic, connection.inferredOpenAIProtocol == .chatCompletions {
                        let responses = routes.map { route -> APIConnection in
                            var alternative = route
                            alternative.openAIProtocol = .responses
                            return alternative
                        }
                        routes.append(contentsOf: responses)
                    }
                }
                next += 1
                guard next < routes.count else { throw LLMClientError.httpError(code, body) }
            }
        }
    }

    static func sendOnce(
        connection: APIConnection,
        preset: ChatPreset,
        messages: [AssembledPromptMessage],
        forceJSONObject: Bool = false,
        imageBase64Lookup: (String) -> String?
    ) async throws -> LLMStreamDelta {
        try await withEndpointFallback(connection) { candidate in
            let request = try buildRequest(
                connection: candidate, preset: preset, messages: messages,
                stream: false, forceJSONObject: forceJSONObject, imageBase64Lookup: imageBase64Lookup
            )
            let (data, response) = try await streamingSession.data(for: request)
            try validateHTTP(response, data: data)
            if let parsed = parseSingleJSONResponse(data, provider: candidate.provider),
               !parsed.contentDelta.isEmpty || !parsed.reasoningDelta.isEmpty {
                return parsed
            }
            throw LLMClientError.emptyResponse
        }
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

        func run(jsonMode: Bool) async throws -> String {
            let reply = try await sendOnce(connection: connection, preset: jsonPreset, messages: messages,
                                           forceJSONObject: jsonMode, imageBase64Lookup: { _ in nil })
            guard !reply.contentDelta.isEmpty else { throw LLMClientError.emptyResponse }
            return extractJSONObjectString(from: reply.contentDelta)
        }
        do {
            return try await run(jsonMode: true)
        } catch LLMClientError.httpError(400, _) {
            // Older proxies may reject the response_format parameter.
            return try await run(jsonMode: false)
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
            let requestProtocol = connection.inferredOpenAIProtocol
            let url = try requestProtocol == .responses ? connection.responsesURL() : connection.chatURL()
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
            if requestProtocol == .responses {
                var input: [[String: Any]] = []
                for msg in normalized.dialogue {
                    var parts: [[String: Any]] = []
                    if !msg.content.isEmpty {
                        parts.append(["type": "input_text", "text": msg.content])
                    }
                    if connection.supportsVision {
                        for imgName in msg.imageFileNames {
                            if let b64 = imageBase64Lookup(imgName) {
                                parts.append([
                                    "type": "input_image",
                                    "image_url": "data:image/jpeg;base64,\(b64)"
                                ])
                            }
                        }
                    }
                    if !parts.isEmpty {
                        input.append(["role": msg.role.rawValue, "content": parts])
                    }
                }
                if !normalized.systemPrompt.isEmpty {
                    input.insert([
                        "role": "system",
                        "content": [["type": "input_text", "text": normalized.systemPrompt]]
                    ], at: 0)
                }
                let resolvedMaxTokens = effectiveMaxResponseTokens(for: connection, preset: preset)
                var body: [String: Any] = [
                    "model": connection.resolvedModel(connection.modelName),
                    "input": input,
                    "max_output_tokens": resolvedMaxTokens,
                    "stream": stream
                ]
                let lowerModel = connection.modelName.lowercased()
                let reasoningModel = ["gpt-5", "gpt-6", "codex", "o1", "o3", "o4", "reasoner", "thinking"]
                    .contains { lowerModel.contains($0) }
                if !reasoningModel {
                    body["temperature"] = preset.temperature
                    body["top_p"] = preset.topP
                }
                if forceJSONObject && !stream {
                    body["text"] = ["format": ["type": "json_object"]]
                }
                req.httpBody = try JSONSerialization.data(withJSONObject: body)
                return req
            }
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

    // These response shapes are deliberately decoded from JSON objects instead of strict Codable
    // models. OpenAI-compatible gateways often preserve the protocol envelope while changing
    // content from a String to an array of text parts, or wrap the response in `result`/`data`.
    // The parser accepts those variations without changing the request contract.
    static func text(from value: Any?, depth: Int = 0) -> String {
        guard depth < 12 else { return "" }
        if let string = value as? String { return string }
        if value is NSNull { return "" }
        if let array = value as? [Any] {
            return array.map { text(from: $0, depth: depth + 1) }.joined()
        }
        if let object = value as? [String: Any] {
            for key in ["text", "output_text", "content", "value", "delta", "choices", "message", "output", "response", "result", "data", "answer", "reply", "completion", "response_text", "generated_text"] {
                if let nested = object[key] {
                    let result = text(from: nested, depth: depth + 1)
                    if !result.isEmpty { return result }
                }
            }
        }
        return ""
    }

    private static func reasoning(from object: [String: Any]) -> String {
        for key in ["reasoning_content", "reasoningContent", "reasoning", "thinking", "thought", "thoughts", "analysis", "analysis_text", "reasoning_text"] {
            let result = text(from: object[key])
            if !result.isEmpty { return result }
        }
        return ""
    }

    private static func visibleText(_ row: [String: Any]) -> String {
        for key in ["content", "text", "output_text", "refusal"] {
            let value = text(from: row[key])
            if !value.isEmpty { return value }
        }
        return ""
    }

    private static func parseOpenAIChoice(_ choice: [String: Any]) -> LLMStreamDelta? {
        let finishReason = choice["finish_reason"] as? String
        let items: [Any?] = [choice["delta"], choice["message"], choice]
        for item in items {
            let row = item as? [String: Any] ?? [:]
            let content = (item as? String) ?? visibleText(row)
            let thought = reasoning(from: row)
            if !content.isEmpty || !thought.isEmpty {
                return LLMStreamDelta(contentDelta: content, reasoningDelta: thought, finishReason: finishReason)
            }
        }
        return finishReason.map { LLMStreamDelta(contentDelta: "", reasoningDelta: "", finishReason: $0) }
    }

    static func parseGenericOpenAI(_ object: [String: Any], depth: Int = 0) -> LLMStreamDelta? {
        guard depth < 12, object["error"] == nil || object["error"] is NSNull,
              object["success"] as? Bool != false, object["status"] as? String != "failed" else { return nil }
        let eventType = (object["type"] as? String ?? "").lowercased()
        if eventType == "error" || eventType == "response.failed" { return nil }
        if let first = (object["choices"] as? [[String: Any]])?.first,
           let parsed = parseOpenAIChoice(first) { return parsed }
        if eventType.contains("reasoning") || eventType.contains("thinking") {
            let delta = text(from: object["delta"] ?? object["text"] ?? object["reasoning"])
            return delta.isEmpty ? nil : LLMStreamDelta(contentDelta: "", reasoningDelta: delta)
        }
        for key in ["response", "result", "data"] {
            if let nested = object[key] as? [String: Any],
               let parsed = parseGenericOpenAI(nested, depth: depth + 1) { return parsed }
        }
        for key in ["output_text", "output", "response", "result", "content", "text", "refusal", "delta", "data", "answer", "reply", "completion", "response_text", "generated_text"] {
            if let value = object[key] {
                if ["response", "result", "data"].contains(key), value is [String: Any] { continue }
                let content = text(from: value)
                if !content.isEmpty {
                    return LLMStreamDelta(contentDelta: content, reasoningDelta: reasoning(from: object))
                }
            }
        }
        let reasoningText = reasoning(from: object)
        return reasoningText.isEmpty ? nil : LLMStreamDelta(contentDelta: "", reasoningDelta: reasoningText)
    }

    static func parseSSEPayload(_ jsonString: String, provider: APIProviderType) -> LLMStreamDelta? {
        guard let data = jsonString.data(using: .utf8),
              let raw = try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed) else {
            // A few non-standard relays stream plain text chunks. Never treat HTML as model text.
            let plain = jsonString.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !plain.isEmpty, !plain.hasPrefix("<"), !plain.hasPrefix("{"), !plain.hasPrefix("[") else { return nil }
            return LLMStreamDelta(contentDelta: plain, reasoningDelta: "")
        }
        if let object = raw as? [String: Any] {
            let eventType = (object["type"] as? String ?? "").lowercased()
            switch provider {
            case .openAICompatible:
                if eventType.hasSuffix(".done") || eventType.hasSuffix(".completed") { return nil }
                return parseGenericOpenAI(object)
            case .anthropicClaude:
                if let delta = object["delta"] as? [String: Any] {
                    let stopReason = delta["stop_reason"] as? String
                    let type = (delta["type"] as? String) ?? ""
                    if type == "thinking_delta" {
                        let thought = text(from: delta["thinking"])
                        return LLMStreamDelta(contentDelta: "", reasoningDelta: thought, finishReason: stopReason)
                    }
                    let visible = text(from: delta["text"] ?? delta["content"])
                    if !visible.isEmpty || stopReason != nil {
                        return LLMStreamDelta(contentDelta: visible, reasoningDelta: "", finishReason: stopReason)
                    }
                }
                let visible = text(from: object["text"] ?? object["content"])
                if !visible.isEmpty { return LLMStreamDelta(contentDelta: visible, reasoningDelta: "") }
                return nil
            case .googleGemini:
                if let candidates = object["candidates"] as? [[String: Any]], let first = candidates.first {
                    let finishReason = first["finishReason"] as? String
                    if let content = first["content"] as? [String: Any],
                       let parts = content["parts"] as? [Any] {
                        var visible = ""
                        var thought = ""
                        for part in parts {
                            guard let row = part as? [String: Any] else { continue }
                            let value = text(from: row["text"])
                            if row["thought"] as? Bool == true { thought += value } else { visible += value }
                        }
                        if !visible.isEmpty || !thought.isEmpty || finishReason != nil {
                            return LLMStreamDelta(contentDelta: visible, reasoningDelta: thought, finishReason: finishReason)
                        }
                    }
                    if let finishReason, !finishReason.isEmpty {
                        return LLMStreamDelta(contentDelta: "", reasoningDelta: "", finishReason: finishReason)
                    }
                }
                return nil
            }
        }
        if let string = raw as? String, !string.isEmpty {
            return LLMStreamDelta(contentDelta: string, reasoningDelta: "")
        }
        return nil
    }

    static func parseSingleJSONResponse(_ data: Data, provider: APIProviderType) -> LLMStreamDelta? {
        guard let raw = try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed) else {
            let plain = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !plain.isEmpty, !plain.hasPrefix("<"), !plain.hasPrefix("{"), !plain.hasPrefix("[") else { return nil }
            if plain.hasPrefix("data:") || plain.hasPrefix("event:") || plain.hasPrefix(":") {
                var reply = LLMStreamDelta(contentDelta: "", reasoningDelta: "")
                for line in plain.split(whereSeparator: { $0.isNewline }) where line.hasPrefix("data:") {
                    let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                    if payload == "[DONE]" { break }
                    guard let part = parseSSEPayload(payload, provider: provider) else { continue }
                    reply.contentDelta += part.contentDelta
                    reply.reasoningDelta += part.reasoningDelta
                    reply.finishReason = part.finishReason ?? reply.finishReason
                }
                return reply.contentDelta.isEmpty && reply.reasoningDelta.isEmpty ? nil : reply
            }
            return LLMStreamDelta(contentDelta: plain, reasoningDelta: "")
        }
        if let string = raw as? String { return LLMStreamDelta(contentDelta: string, reasoningDelta: "") }
        guard let object = raw as? [String: Any] else { return nil }
        switch provider {
        case .openAICompatible:
            return parseGenericOpenAI(object)
        case .anthropicClaude:
            if let contentArr = object["content"] as? [Any] {
                var textOut = ""
                var thinkOut = ""
                for value in contentArr {
                    guard let item = value as? [String: Any] else { continue }
                    textOut += text(from: item["text"])
                    thinkOut += text(from: item["thinking"] ?? item["reasoning"])
                }
                if !textOut.isEmpty || !thinkOut.isEmpty {
                    return LLMStreamDelta(contentDelta: textOut, reasoningDelta: thinkOut)
                }
            }
            let visible = text(from: object["text"] ?? object["content"])
            if !visible.isEmpty { return LLMStreamDelta(contentDelta: visible, reasoningDelta: "") }
            return nil
        case .googleGemini:
            if let candidates = object["candidates"] as? [[String: Any]],
               let content = candidates.first?["content"] as? [String: Any],
               let parts = content["parts"] as? [Any] {
                var textOut = ""
                var thinkOut = ""
                for value in parts {
                    guard let item = value as? [String: Any] else { continue }
                    let value = text(from: item["text"])
                    if item["thought"] as? Bool == true { thinkOut += value } else { textOut += value }
                }
                if !textOut.isEmpty || !thinkOut.isEmpty {
                    return LLMStreamDelta(contentDelta: textOut, reasoningDelta: thinkOut)
                }
            }
            let visible = text(from: object["text"])
            if !visible.isEmpty { return LLMStreamDelta(contentDelta: visible, reasoningDelta: "") }
            return nil
        }
    }

    static func checkFirstLine(_ line: String) throws {
        if Data(line.utf8.prefix(512)).documentPrefix.isHTMLDocument { throw LLMClientError.webPage }
    }

    static func validateHTTP(_ response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else { return }
        guard (200...299).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? "Unknown error"
            throw LLMClientError.httpError(http.statusCode, body)
        }
        if data.documentPrefix.isHTMLDocument { throw LLMClientError.webPage }
    }
}
