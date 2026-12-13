import Foundation

enum PromptBlockRole: String, Codable, CaseIterable, Sendable {
    case system
    case user
    case assistant

    var displayLabel: String {
        switch self {
        case .system: return "系统"
        case .user: return "用户"
        case .assistant: return "角色"
        }
    }
}

enum PromptBlockKind: String, Codable, CaseIterable, Sendable {
    case mainSystem = "main"
    case worldInfoBefore = "worldInfoBefore"
    case persona = "personaDescription"
    case charDescription = "charDescription"
    case charPersonality = "charPersonality"
    case scenario = "scenario"
    case dialogueExamples = "dialogueExamples"
    case worldInfoAfter = "worldInfoAfter"
    case memorySummary = "memorySummary"
    case chatHistory = "chatHistory"
    case postHistoryInstructions = "jailbreak"
    case custom = "custom"

    var defaultTitle: String {
        switch self {
        case .mainSystem: return "主系统指令"
        case .worldInfoBefore: return "世界书（角色前）"
        case .persona: return "用户人设"
        case .charDescription: return "角色设定"
        case .charPersonality: return "角色性格"
        case .scenario: return "情景背景"
        case .dialogueExamples: return "示例对话"
        case .worldInfoAfter: return "世界书（角色后）"
        case .memorySummary: return "长记忆摘要"
        case .chatHistory: return "聊天记录"
        case .postHistoryInstructions: return "历史后强化指令"
        case .custom: return "自定义提示词"
        }
    }

    var isDynamicMarker: Bool {
        switch self {
        case .worldInfoBefore, .persona, .charDescription, .charPersonality,
             .scenario, .dialogueExamples, .worldInfoAfter, .memorySummary, .chatHistory:
            return true
        case .mainSystem, .postHistoryInstructions, .custom:
            return false
        }
    }
}

struct PromptBlock: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var identifier: String
    var name: String
    var kind: PromptBlockKind
    var role: PromptBlockRole
    var content: String
    var isEnabled: Bool
    var injectionDepth: Int?

    init(
        id: UUID = UUID(),
        identifier: String = UUID().uuidString,
        name: String,
        kind: PromptBlockKind = .custom,
        role: PromptBlockRole = .system,
        content: String = "",
        isEnabled: Bool = true,
        injectionDepth: Int? = nil
    ) {
        self.id = id
        self.identifier = identifier
        self.name = name
        self.kind = kind
        self.role = role
        self.content = content
        self.isEnabled = isEnabled
        self.injectionDepth = injectionDepth
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.identifier = try c.decodeIfPresent(String.self, forKey: .identifier) ?? UUID().uuidString
        self.name = try c.decodeIfPresent(String.self, forKey: .name) ?? "提示词块"
        self.kind = try c.decodeIfPresent(PromptBlockKind.self, forKey: .kind) ?? .custom
        self.role = try c.decodeIfPresent(PromptBlockRole.self, forKey: .role) ?? .system
        self.content = try c.decodeIfPresent(String.self, forKey: .content) ?? ""
        self.isEnabled = try c.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        self.injectionDepth = try c.decodeIfPresent(Int.self, forKey: .injectionDepth)
    }
}

struct ChatPreset: Identifiable, Codable, Hashable, Sendable {
    static let defaultContextTokens = 512 * 1024
    var id: UUID
    var name: String
    var note: String
    var temperature: Double
    var topP: Double
    var topK: Int
    var frequencyPenalty: Double
    var presencePenalty: Double
    var maxResponseTokens: Int
    var maxContextTokens: Int
    var streamResponse: Bool
    var autoContinueEnabled: Bool
    var targetMinWordCount: Int
    var maxAutoContinueRounds: Int
    var promptBlocks: [PromptBlock]
    var isBuiltIn: Bool
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        note: String = "",
        temperature: Double = 0.85,
        topP: Double = 0.95,
        topK: Int = 40,
        frequencyPenalty: Double = 0.0,
        presencePenalty: Double = 0.0,
        maxResponseTokens: Int = 1200,
        maxContextTokens: Int = ChatPreset.defaultContextTokens,
        streamResponse: Bool = true,
        autoContinueEnabled: Bool = false,
        targetMinWordCount: Int = 2000,
        maxAutoContinueRounds: Int = 5,
        promptBlocks: [PromptBlock] = ChatPreset.defaultBlocks(),
        isBuiltIn: Bool = false,
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.note = note
        self.temperature = temperature
        self.topP = topP
        self.topK = topK
        self.frequencyPenalty = frequencyPenalty
        self.presencePenalty = presencePenalty
        self.maxResponseTokens = maxResponseTokens
        self.maxContextTokens = maxContextTokens
        self.streamResponse = streamResponse
        self.autoContinueEnabled = autoContinueEnabled
        self.targetMinWordCount = targetMinWordCount
        self.maxAutoContinueRounds = maxAutoContinueRounds
        self.promptBlocks = promptBlocks
        self.isBuiltIn = isBuiltIn
        self.updatedAt = updatedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.name = try c.decodeIfPresent(String.self, forKey: .name) ?? "默认预设"
        self.note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        self.temperature = try c.decodeIfPresent(Double.self, forKey: .temperature) ?? 0.85
        self.topP = try c.decodeIfPresent(Double.self, forKey: .topP) ?? 0.95
        self.topK = try c.decodeIfPresent(Int.self, forKey: .topK) ?? 40
        self.frequencyPenalty = try c.decodeIfPresent(Double.self, forKey: .frequencyPenalty) ?? 0.0
        self.presencePenalty = try c.decodeIfPresent(Double.self, forKey: .presencePenalty) ?? 0.0
        self.maxResponseTokens = try c.decodeIfPresent(Int.self, forKey: .maxResponseTokens) ?? 1200
        self.maxContextTokens = try c.decodeIfPresent(Int.self, forKey: .maxContextTokens) ?? ChatPreset.defaultContextTokens
        self.streamResponse = try c.decodeIfPresent(Bool.self, forKey: .streamResponse) ?? true
        self.autoContinueEnabled = try c.decodeIfPresent(Bool.self, forKey: .autoContinueEnabled) ?? false
        self.targetMinWordCount = try c.decodeIfPresent(Int.self, forKey: .targetMinWordCount) ?? 2000
        self.maxAutoContinueRounds = try c.decodeIfPresent(Int.self, forKey: .maxAutoContinueRounds) ?? 5
        self.promptBlocks = try c.decodeIfPresent([PromptBlock].self, forKey: .promptBlocks) ?? ChatPreset.defaultBlocks()
        self.isBuiltIn = try c.decodeIfPresent(Bool.self, forKey: .isBuiltIn) ?? false
        self.updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
    }

    static func defaultBlocks(
        mainPrompt: String = "请完全沉浸于角色扮演中，始终以 {{char}} 的视角、语气和性格与 {{user}} 互动。保持细节描写生动自然，严禁跳出角色或替 {{user}} 做决定。",
        postHistory: String = "请紧接上文自然推进剧情，保持角色设定与世界观一致，使用中文回复（除非角色设定另有语言要求）。"
    ) -> [PromptBlock] {
        [
            PromptBlock(identifier: "main", name: "主系统指令", kind: .mainSystem, role: .system, content: mainPrompt),
            PromptBlock(identifier: "worldInfoBefore", name: "世界书（角色前）", kind: .worldInfoBefore, role: .system),
            PromptBlock(identifier: "personaDescription", name: "用户人设", kind: .persona, role: .system),
            PromptBlock(identifier: "charDescription", name: "角色设定", kind: .charDescription, role: .system),
            PromptBlock(identifier: "charPersonality", name: "角色性格", kind: .charPersonality, role: .system),
            PromptBlock(identifier: "scenario", name: "情景背景", kind: .scenario, role: .system),
            PromptBlock(identifier: "worldInfoAfter", name: "世界书（角色后）", kind: .worldInfoAfter, role: .system),
            PromptBlock(identifier: "dialogueExamples", name: "示例对话", kind: .dialogueExamples, role: .system),
            PromptBlock(identifier: "memorySummary", name: "长记忆摘要", kind: .memorySummary, role: .system),
            PromptBlock(identifier: "chatHistory", name: "聊天记录", kind: .chatHistory, role: .system),
            PromptBlock(identifier: "jailbreak", name: "历史后强化指令", kind: .postHistoryInstructions, role: .system, content: postHistory)
        ]
    }
}
