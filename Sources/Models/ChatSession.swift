import Foundation

enum MessageRole: String, Codable, Sendable {
    case system
    case user
    case assistant
}

struct ChatMessage: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var role: MessageRole
    var senderName: String
    var speakerCharacterId: UUID?
    var swipes: [String]
    var currentSwipeIndex: Int
    var reasoningSwipes: [String]
    var renderedHTMLSwipes: [String]
    var stateDigestSwipes: [String]
    var imageFileNames: [String]
    var createdAt: Date
    var isHiddenFromPrompt: Bool

    init(
        id: UUID = UUID(),
        role: MessageRole,
        senderName: String,
        speakerCharacterId: UUID? = nil,
        content: String,
        swipes: [String]? = nil,
        currentSwipeIndex: Int = 0,
        reasoning: String = "",
        renderedHTML: String = "",
        stateDigest: String = "",
        imageFileNames: [String] = [],
        createdAt: Date = Date(),
        isHiddenFromPrompt: Bool = false
    ) {
        self.id = id
        self.role = role
        self.senderName = senderName
        self.speakerCharacterId = speakerCharacterId
        let resolvedSwipes = (swipes?.isEmpty == false) ? swipes! : [content]
        self.swipes = resolvedSwipes
        self.currentSwipeIndex = min(max(0, currentSwipeIndex), max(0, resolvedSwipes.count - 1))
        var reasons = Array(repeating: "", count: resolvedSwipes.count)
        if !reasons.isEmpty {
            reasons[self.currentSwipeIndex] = reasoning
        }
        self.reasoningSwipes = reasons
        var htmls = Array(repeating: "", count: resolvedSwipes.count)
        var digests = Array(repeating: "", count: resolvedSwipes.count)
        if !htmls.isEmpty {
            htmls[self.currentSwipeIndex] = renderedHTML
            digests[self.currentSwipeIndex] = stateDigest
        }
        self.renderedHTMLSwipes = htmls
        self.stateDigestSwipes = digests
        self.imageFileNames = imageFileNames
        self.createdAt = createdAt
        self.isHiddenFromPrompt = isHiddenFromPrompt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.role = try c.decodeIfPresent(MessageRole.self, forKey: .role) ?? .assistant
        self.senderName = try c.decodeIfPresent(String.self, forKey: .senderName) ?? ""
        self.speakerCharacterId = try c.decodeIfPresent(UUID.self, forKey: .speakerCharacterId)
        let decodedSwipes = try c.decodeIfPresent([String].self, forKey: .swipes) ?? [""]
        self.swipes = decodedSwipes.isEmpty ? [""] : decodedSwipes
        let idx = try c.decodeIfPresent(Int.self, forKey: .currentSwipeIndex) ?? 0
        self.currentSwipeIndex = min(max(0, idx), max(0, self.swipes.count - 1))
        var reasons = try c.decodeIfPresent([String].self, forKey: .reasoningSwipes) ?? []
        while reasons.count < self.swipes.count { reasons.append("") }
        self.reasoningSwipes = reasons
        var htmls = try c.decodeIfPresent([String].self, forKey: .renderedHTMLSwipes) ?? []
        while htmls.count < self.swipes.count { htmls.append("") }
        self.renderedHTMLSwipes = htmls
        var digests = try c.decodeIfPresent([String].self, forKey: .stateDigestSwipes) ?? []
        while digests.count < self.swipes.count { digests.append("") }
        self.stateDigestSwipes = digests
        self.imageFileNames = try c.decodeIfPresent([String].self, forKey: .imageFileNames) ?? []
        self.createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        self.isHiddenFromPrompt = try c.decodeIfPresent(Bool.self, forKey: .isHiddenFromPrompt) ?? false
    }

    var content: String {
        get {
            guard swipes.indices.contains(currentSwipeIndex) else { return swipes.first ?? "" }
            return swipes[currentSwipeIndex]
        }
        set {
            if swipes.isEmpty {
                swipes = [newValue]
                reasoningSwipes = [""]
                currentSwipeIndex = 0
            } else {
                let idx = min(max(0, currentSwipeIndex), swipes.count - 1)
                swipes[idx] = newValue
            }
        }
    }

    var reasoning: String {
        get {
            guard reasoningSwipes.indices.contains(currentSwipeIndex) else { return "" }
            return reasoningSwipes[currentSwipeIndex]
        }
        set {
            while reasoningSwipes.count < max(1, swipes.count) {
                reasoningSwipes.append("")
            }
            let idx = min(max(0, currentSwipeIndex), reasoningSwipes.count - 1)
            reasoningSwipes[idx] = newValue
        }
    }

    var renderedHTML: String {
        get {
            guard renderedHTMLSwipes.indices.contains(currentSwipeIndex) else { return "" }
            return renderedHTMLSwipes[currentSwipeIndex]
        }
        set {
            while renderedHTMLSwipes.count < max(1, swipes.count) { renderedHTMLSwipes.append("") }
            let idx = min(max(0, currentSwipeIndex), renderedHTMLSwipes.count - 1)
            renderedHTMLSwipes[idx] = newValue
        }
    }

    var stateDigest: String {
        get {
            guard stateDigestSwipes.indices.contains(currentSwipeIndex) else { return "" }
            return stateDigestSwipes[currentSwipeIndex]
        }
        set {
            while stateDigestSwipes.count < max(1, swipes.count) { stateDigestSwipes.append("") }
            let idx = min(max(0, currentSwipeIndex), stateDigestSwipes.count - 1)
            stateDigestSwipes[idx] = newValue
        }
    }

    mutating func appendSwipe(_ text: String, reasoning: String = "") {
        swipes.append(text)
        while reasoningSwipes.count < swipes.count - 1 { reasoningSwipes.append("") }
        reasoningSwipes.append(reasoning)
        while renderedHTMLSwipes.count < swipes.count - 1 { renderedHTMLSwipes.append("") }
        renderedHTMLSwipes.append("")
        while stateDigestSwipes.count < swipes.count - 1 { stateDigestSwipes.append("") }
        stateDigestSwipes.append("")
        currentSwipeIndex = swipes.count - 1
    }
}

struct UserPersona: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var name: String
    var description: String
    var avatarFileName: String?
    var isDefault: Bool

    init(
        id: UUID = UUID(),
        name: String,
        description: String = "",
        avatarFileName: String? = nil,
        isDefault: Bool = false
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.avatarFileName = avatarFileName
        self.isDefault = isDefault
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.name = try c.decodeIfPresent(String.self, forKey: .name) ?? "旅人"
        self.description = try c.decodeIfPresent(String.self, forKey: .description) ?? ""
        self.avatarFileName = try c.decodeIfPresent(String.self, forKey: .avatarFileName)
        self.isDefault = try c.decodeIfPresent(Bool.self, forKey: .isDefault) ?? false
    }
}

struct QuickPhrase: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var title: String
    var content: String

    init(id: UUID = UUID(), title: String, content: String) {
        self.id = id
        self.title = title
        self.content = content
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.title = try c.decodeIfPresent(String.self, forKey: .title) ?? "短语"
        self.content = try c.decodeIfPresent(String.self, forKey: .content) ?? ""
    }
}

struct ChatSessionStats: Sendable {
    let companionDays: Int
    let messageCount: Int
    let totalCharacters: Int
}

struct ChatSession: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var title: String
    var characterIds: [UUID]
    var isGroupChat: Bool
    var messages: [ChatMessage]
    var presetId: UUID?
    var apiConnectionId: UUID?
    var apiRouteId: UUID?
    var personaId: UUID?
    var themeId: UUID?
    var attachedLorebookIds: [UUID]
    var attachedRegexIds: [UUID]?
    var longMemoryEnabled: Bool
    var autoSummaryInterval: Int
    var memorySummary: String
    var authorNote: String
    var authorNoteDepth: Int
    var fontScalePercent: Int
    var useListStyle: Bool
    var enableBackground: Bool
    var enableRichHTMLRendering: Bool
    var htmlRendererConnectionId: UUID?
    var htmlRendererPrompt: String
    var htmlTriggersStoryContinue: Bool
    var stripHTMLFromStoryContext: Bool
    var targetMinWordCountOverride: Int?
    var maxAutoContinueRoundsOverride: Int?
    var chatVariables: [String: String]
    var isPinned: Bool
    var createdAt: Date
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        title: String,
        characterIds: [UUID],
        isGroupChat: Bool = false,
        messages: [ChatMessage] = [],
        presetId: UUID? = nil,
        apiConnectionId: UUID? = nil,
        apiRouteId: UUID? = nil,
        personaId: UUID? = nil,
        themeId: UUID? = nil,
        attachedLorebookIds: [UUID] = [],
        attachedRegexIds: [UUID]? = nil,
        longMemoryEnabled: Bool = true,
        autoSummaryInterval: Int = 10,
        memorySummary: String = "",
        authorNote: String = "",
        authorNoteDepth: Int = 3,
        fontScalePercent: Int = 100,
        useListStyle: Bool = false,
        enableBackground: Bool = true,
        enableRichHTMLRendering: Bool = true,
        htmlRendererConnectionId: UUID? = nil,
        htmlRendererPrompt: String = ChatSession.defaultHTMLRendererPrompt,
        htmlTriggersStoryContinue: Bool = false,
        stripHTMLFromStoryContext: Bool = true,
        targetMinWordCountOverride: Int? = nil,
        maxAutoContinueRoundsOverride: Int? = nil,
        chatVariables: [String: String] = [:],
        isPinned: Bool = false,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.characterIds = characterIds
        self.isGroupChat = isGroupChat
        self.messages = messages
        self.presetId = presetId
        self.apiConnectionId = apiConnectionId
        self.apiRouteId = apiRouteId
        self.personaId = personaId
        self.themeId = themeId
        self.attachedLorebookIds = attachedLorebookIds
        self.attachedRegexIds = attachedRegexIds
        self.longMemoryEnabled = longMemoryEnabled
        self.autoSummaryInterval = autoSummaryInterval
        self.memorySummary = memorySummary
        self.authorNote = authorNote
        self.authorNoteDepth = authorNoteDepth
        self.fontScalePercent = fontScalePercent
        self.useListStyle = useListStyle
        self.enableBackground = enableBackground
        self.enableRichHTMLRendering = enableRichHTMLRendering
        self.htmlRendererConnectionId = htmlRendererConnectionId
        self.htmlRendererPrompt = htmlRendererPrompt
        self.htmlTriggersStoryContinue = htmlTriggersStoryContinue
        self.stripHTMLFromStoryContext = stripHTMLFromStoryContext
        self.targetMinWordCountOverride = targetMinWordCountOverride
        self.maxAutoContinueRoundsOverride = maxAutoContinueRoundsOverride
        self.chatVariables = chatVariables
        self.isPinned = isPinned
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.title = try c.decodeIfPresent(String.self, forKey: .title) ?? "新对话"
        self.characterIds = try c.decodeIfPresent([UUID].self, forKey: .characterIds) ?? []
        self.isGroupChat = try c.decodeIfPresent(Bool.self, forKey: .isGroupChat) ?? (self.characterIds.count > 1)
        self.messages = try c.decodeIfPresent([ChatMessage].self, forKey: .messages) ?? []
        self.presetId = try c.decodeIfPresent(UUID.self, forKey: .presetId)
        self.apiConnectionId = try c.decodeIfPresent(UUID.self, forKey: .apiConnectionId)
        self.apiRouteId = try c.decodeIfPresent(UUID.self, forKey: .apiRouteId)
        self.personaId = try c.decodeIfPresent(UUID.self, forKey: .personaId)
        self.themeId = try c.decodeIfPresent(UUID.self, forKey: .themeId)
        self.attachedLorebookIds = try c.decodeIfPresent([UUID].self, forKey: .attachedLorebookIds) ?? []
        self.attachedRegexIds = try c.decodeIfPresent([UUID].self, forKey: .attachedRegexIds)
        self.longMemoryEnabled = try c.decodeIfPresent(Bool.self, forKey: .longMemoryEnabled) ?? true
        self.autoSummaryInterval = try c.decodeIfPresent(Int.self, forKey: .autoSummaryInterval) ?? 10
        self.memorySummary = try c.decodeIfPresent(String.self, forKey: .memorySummary) ?? ""
        self.authorNote = try c.decodeIfPresent(String.self, forKey: .authorNote) ?? ""
        self.authorNoteDepth = try c.decodeIfPresent(Int.self, forKey: .authorNoteDepth) ?? 3
        self.fontScalePercent = try c.decodeIfPresent(Int.self, forKey: .fontScalePercent) ?? 100
        self.useListStyle = try c.decodeIfPresent(Bool.self, forKey: .useListStyle) ?? false
        self.enableBackground = try c.decodeIfPresent(Bool.self, forKey: .enableBackground) ?? true
        self.enableRichHTMLRendering = try c.decodeIfPresent(Bool.self, forKey: .enableRichHTMLRendering) ?? true
        self.htmlRendererConnectionId = try c.decodeIfPresent(UUID.self, forKey: .htmlRendererConnectionId)
        self.htmlRendererPrompt = try c.decodeIfPresent(String.self, forKey: .htmlRendererPrompt) ?? ChatSession.defaultHTMLRendererPrompt
        self.htmlTriggersStoryContinue = try c.decodeIfPresent(Bool.self, forKey: .htmlTriggersStoryContinue) ?? false
        self.stripHTMLFromStoryContext = try c.decodeIfPresent(Bool.self, forKey: .stripHTMLFromStoryContext) ?? true
        self.targetMinWordCountOverride = try c.decodeIfPresent(Int.self, forKey: .targetMinWordCountOverride)
        self.maxAutoContinueRoundsOverride = try c.decodeIfPresent(Int.self, forKey: .maxAutoContinueRoundsOverride)
        self.chatVariables = try c.decodeIfPresent([String: String].self, forKey: .chatVariables) ?? [:]
        self.isPinned = try c.decodeIfPresent(Bool.self, forKey: .isPinned) ?? false
        self.createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        self.updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
    }

    var primaryCharacterId: UUID? {
        characterIds.first
    }

    var lastPreviewText: String {
        guard let last = messages.last else { return "暂无消息" }
        let cleaned = last.content.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "（空白消息）" : cleaned
    }

    func computeStats(now: Date = Date()) -> ChatSessionStats {
        let days = max(0, Calendar.current.dateComponents([.day], from: createdAt, to: now).day ?? 0)
        let chars = messages.reduce(0) { $0 + $1.content.count }
        return ChatSessionStats(companionDays: days, messageCount: messages.count, totalCharacters: chars)
    }

    static let defaultHTMLRendererPrompt = """
    你是角色扮演界面的前端视觉渲染助手。请根据最新剧情，生成一张精美的暗夜香槟金风格 HTML+CSS 状态/场景卡片（使用内联 <style> 与 <div>，适配手机宽度，包含时间、地点、人物情绪/好感/当前状态或关键道具）。
    请先在开头输出一行 <state>时间|地点|情绪|关键数值</state>（30字以内极简纯文本摘要，供剧情模型零开销同步状态），紧接着直接输出可渲染的 HTML 代码，不要多余解释。
    """
}
