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
        case .openAICompatible: return "OpenAI 兼容"
        case .anthropicClaude: return "Claude"
        case .googleGemini: return "Gemini"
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
