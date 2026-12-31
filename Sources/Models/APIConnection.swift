import Foundation

enum APIProviderType: String, Codable, CaseIterable, Sendable {
    case openAICompatible = "openai_compatible"
    case anthropicClaude = "anthropic_claude"
    case googleGemini = "google_gemini"

    var displayTitle: String {
        switch self {
        case .openAICompatible: return "OpenAI 兼容（OpenRouter / DeepSeek / 反代 / Ollama）"
        case .anthropicClaude: return "Anthropic Claude 原生"
        case .googleGemini: return "Google Gemini 原生"
        }
    }

    var shortLabel: String {
        switch self {
        case .openAICompatible: return "openai_protocol"
        case .anthropicClaude: return "anthropic"
        case .googleGemini: return "gemini"
        }
    }

    var defaultBaseURL: String {
        switch self {
        case .openAICompatible: return "https://api.openai.com/v1"
        case .anthropicClaude: return "https://api.anthropic.com/v1"
        case .googleGemini: return "https://generativelanguage.googleapis.com/v1beta"
        }
    }

    var defaultModelName: String {
        switch self {
        case .openAICompatible: return "gpt-4o-mini"
        case .anthropicClaude: return "claude-3-7-sonnet-latest"
        case .googleGemini: return "gemini-2.5-flash"
        }
    }
}

enum OpenAICompatibleProtocol: String, Codable, CaseIterable, Sendable {
    case automatic = "automatic"
    case chatCompletions = "chat_completions"
    case responses = "responses"

    var displayTitle: String {
        switch self {
        case .automatic: return "自动兼容"
        case .chatCompletions: return "Chat Completions"
        case .responses: return "Responses"
        }
    }

    var hint: String {
        switch self {
        case .automatic: return "默认使用 Chat Completions，完整地址填入 /responses 时自动切换。"
        case .chatCompletions: return "请求 /chat/completions，适用于多数 OpenAI 兼容中转。"
        case .responses: return "请求 /responses，适用于 GPT/Codex 等 Responses 专用模型。"
        }
    }
}

struct APIConnection: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var name: String
    var provider: APIProviderType
    var exactChatEndpoint = false
    var openAIProtocol: OpenAICompatibleProtocol
    var baseURL: String
    var apiKey: String
    var modelName: String
    var availableModels: [String]
    var supportsVision: Bool
    var customHeaders: [String: String]
    var isDefault: Bool
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        provider: APIProviderType = .openAICompatible,
        baseURL: String? = nil,
        openAIProtocol: OpenAICompatibleProtocol = .automatic,
        apiKey: String = "",
        modelName: String? = nil,
        availableModels: [String] = [],
        supportsVision: Bool = true,
        customHeaders: [String: String] = [:],
        isDefault: Bool = false,
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.provider = provider
        self.baseURL = baseURL ?? provider.defaultBaseURL
        self.openAIProtocol = openAIProtocol
        self.apiKey = apiKey
        self.modelName = modelName ?? provider.defaultModelName
        self.availableModels = availableModels
        self.supportsVision = supportsVision
        self.customHeaders = customHeaders
        self.isDefault = isDefault
        self.updatedAt = updatedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.name = try c.decodeIfPresent(String.self, forKey: .name) ?? "自定义接口"
        let prov = try c.decodeIfPresent(APIProviderType.self, forKey: .provider) ?? .openAICompatible
        self.provider = prov
        self.exactChatEndpoint = try c.decodeIfPresent(Bool.self, forKey: .exactChatEndpoint) ?? false
        self.openAIProtocol = try c.decodeIfPresent(OpenAICompatibleProtocol.self, forKey: .openAIProtocol) ?? .automatic
        self.baseURL = try c.decodeIfPresent(String.self, forKey: .baseURL) ?? prov.defaultBaseURL
        self.apiKey = try c.decodeIfPresent(String.self, forKey: .apiKey) ?? ""
        self.modelName = try c.decodeIfPresent(String.self, forKey: .modelName) ?? prov.defaultModelName
        self.availableModels = try c.decodeIfPresent([String].self, forKey: .availableModels) ?? []
        self.supportsVision = try c.decodeIfPresent(Bool.self, forKey: .supportsVision) ?? true
        self.customHeaders = try c.decodeIfPresent([String: String].self, forKey: .customHeaders) ?? [:]
        self.isDefault = try c.decodeIfPresent(Bool.self, forKey: .isDefault) ?? false
        self.updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
    }
}

enum APIRouteStrategy: String, Codable, CaseIterable, Sendable {
    case smartRoundRobin = "smart_round_robin"
    case sequentialFailover = "sequential_failover"
    case randomSelection = "random_selection"

    var displayTitle: String {
        switch self {
        case .smartRoundRobin: return "智能轮询"
        case .sequentialFailover: return "顺序故障转移"
        case .randomSelection: return "随机分发"
        }
    }
}

struct APIRoute: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var name: String
    var strategy: APIRouteStrategy
    var retryCount: Int
    var logLength: Int
    var connectionIds: [UUID]
    var roundRobinCursor: Int
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        strategy: APIRouteStrategy = .smartRoundRobin,
        retryCount: Int = 3,
        logLength: Int = 100,
        connectionIds: [UUID] = [],
        roundRobinCursor: Int = 0,
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.strategy = strategy
        self.retryCount = retryCount
        self.logLength = logLength
        self.connectionIds = connectionIds
        self.roundRobinCursor = roundRobinCursor
        self.updatedAt = updatedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.name = try c.decodeIfPresent(String.self, forKey: .name) ?? "自定义路由"
        self.strategy = try c.decodeIfPresent(APIRouteStrategy.self, forKey: .strategy) ?? .smartRoundRobin
        self.retryCount = try c.decodeIfPresent(Int.self, forKey: .retryCount) ?? 3
        self.logLength = try c.decodeIfPresent(Int.self, forKey: .logLength) ?? 100
        self.connectionIds = try c.decodeIfPresent([UUID].self, forKey: .connectionIds) ?? []
        self.roundRobinCursor = try c.decodeIfPresent(Int.self, forKey: .roundRobinCursor) ?? 0
        self.updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
    }

    /// Computes the ordered failover list of connections for one request attempt sequence.
    func orderedCandidateIds(available: [APIConnection]) -> [UUID] {
        let validSet = Set(available.map(\.id))
        let validIds = connectionIds.filter { validSet.contains($0) }
        guard !validIds.isEmpty else { return [] }

        switch strategy {
        case .sequentialFailover:
            return validIds
        case .smartRoundRobin:
            let start = abs(roundRobinCursor) % validIds.count
            return Array(validIds[start...]) + Array(validIds[..<start])
        case .randomSelection:
            return validIds.shuffled()
        }
    }
}

extension APIConnection {
    var isOfficialDeepSeek: Bool {
        provider == .openAICompatible && (try? chatURL().host?.lowercased()) == "api.deepseek.com"
    }

    func resolvedModel(_ raw: String) -> String {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isOfficialDeepSeek else { return name }
        switch name {
        case "deepseek-chat", "deepseek-reasoner", "deepseek-v4-flash": return "deepseek-flash"
        default: return name
        }
    }

    func chatURL(models: Bool = false) throws -> URL {
        let raw = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var parts = URLComponents(string: raw),
              let host = parts.host?.lowercased(), !host.isEmpty,
              parts.scheme?.lowercased() == "https" || (parts.scheme?.lowercased() == "http" && host != "api.deepseek.com"),
              parts.user == nil, parts.password == nil, parts.fragment == nil else {
            throw LLMClientError.invalidBaseURL
        }
        if !exactChatEndpoint || models {
            var path = parts.percentEncodedPath
            while path.hasSuffix("/") { path.removeLast() }
            let suffix = "/chat/completions"
            if path.lowercased().hasSuffix(suffix) { path.removeLast(suffix.count) }
            else if path.lowercased().hasSuffix("/responses") { path.removeLast("/responses".count) }
            else if models && exactChatEndpoint { throw LLMClientError.invalidBaseURL }
            if path.lowercased().hasSuffix("/models") { path.removeLast("/models".count) }
            parts.percentEncodedPath = path + (models ? "/models" : suffix)
        }
        guard let url = parts.url else { throw LLMClientError.invalidBaseURL }
        return url
    }

    func responsesURL() throws -> URL {
        let raw = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var parts = URLComponents(string: raw),
              let host = parts.host?.lowercased(), !host.isEmpty,
              parts.scheme?.lowercased() == "https" || (parts.scheme?.lowercased() == "http" && host != "api.deepseek.com"),
              parts.user == nil, parts.password == nil, parts.fragment == nil else {
            throw LLMClientError.invalidBaseURL
        }
        var path = parts.percentEncodedPath
        while path.hasSuffix("/") { path.removeLast() }
        if exactChatEndpoint {
            guard let url = parts.url else { throw LLMClientError.invalidBaseURL }
            return url
        }
        if path.lowercased().hasSuffix("/chat/completions") {
            path.removeLast("/chat/completions".count)
        } else if path.lowercased().hasSuffix("/responses") {
            path.removeLast("/responses".count)
        } else if path.lowercased().hasSuffix("/models") {
            path.removeLast("/models".count)
        }
        parts.percentEncodedPath = path + "/responses"
        guard let url = parts.url else { throw LLMClientError.invalidBaseURL }
        return url
    }

    func modelsURL() throws -> URL {
        let raw = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var parts = URLComponents(string: raw),
              let host = parts.host?.lowercased(), !host.isEmpty,
              parts.scheme?.lowercased() == "https" || (parts.scheme?.lowercased() == "http" && host != "api.deepseek.com"),
              parts.user == nil, parts.password == nil, parts.fragment == nil else {
            throw LLMClientError.invalidBaseURL
        }
        var path = parts.percentEncodedPath
        while path.hasSuffix("/") { path.removeLast() }
        var removedKnownEndpoint = false
        for suffix in ["/chat/completions", "/responses", "/models"] where path.lowercased().hasSuffix(suffix) {
            path.removeLast(suffix.count)
            removedKnownEndpoint = true
            break
        }
        if exactChatEndpoint && !removedKnownEndpoint { throw LLMClientError.invalidBaseURL }
        parts.percentEncodedPath = path + "/models"
        guard let url = parts.url else { throw LLMClientError.invalidBaseURL }
        return url
    }

    var inferredOpenAIProtocol: OpenAICompatibleProtocol {
        guard provider == .openAICompatible else { return .chatCompletions }
        if openAIProtocol != .automatic { return openAIProtocol }
        let path = URLComponents(string: baseURL.trimmingCharacters(in: .whitespacesAndNewlines))?.path.lowercased() ?? ""
        return path.split(separator: "/").last == "responses" ? .responses : .chatCompletions
    }

    /// An explicit custom endpoint may legitimately be a root URL. Offer an edit
    /// in the connection sheet, without rerouting saved conversations or retries.
    var suggestedChatEndpoint: URL? {
        guard provider == .openAICompatible, exactChatEndpoint,
              let original = try? chatURL(),
              let parts = URLComponents(url: original, resolvingAgainstBaseURL: false) else { return nil }
        let path = parts.percentEncodedPath.lowercased().split(separator: "/")
        var base = self
        base.exactChatEndpoint = false
        if path.isEmpty {
            guard let versioned = base.v1BaseURL else { return nil }
            base.baseURL = versioned
        } else if path.last != "v1" && path.last != "models" {
            return nil
        }
        return inferredOpenAIProtocol == .responses ? (try? base.responsesURL()) : (try? base.chatURL())
    }

    /// Some gateways document only their host while exposing the OpenAI-compatible API below /v1.
    /// Used for an explicit editor suggestion or a missing-route retry. Never change the saved base.
    var v1BaseURL: String? {
        guard provider == .openAICompatible, !exactChatEndpoint,
              var parts = URLComponents(string: baseURL.trimmingCharacters(in: .whitespacesAndNewlines)),
              let host = parts.host, !host.isEmpty,
              parts.percentEncodedPath.trimmingCharacters(in: CharacterSet(charactersIn: "/")).isEmpty else { return nil }
        parts.percentEncodedPath = "/v1"
        return parts.string
    }
}
