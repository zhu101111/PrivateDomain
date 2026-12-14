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

struct APIConnection: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var name: String
    var provider: APIProviderType
    var exactChatEndpoint = false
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
            if path.hasSuffix(suffix) { path.removeLast(suffix.count) }
            else if models && exactChatEndpoint { throw LLMClientError.invalidBaseURL }
            if path.hasSuffix("/models") { path.removeLast("/models".count) }
            parts.percentEncodedPath = path + (models ? "/models" : suffix)
        }
        guard let url = parts.url else { throw LLMClientError.invalidBaseURL }
        return url
    }
}
