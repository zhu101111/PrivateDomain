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

enum MemorySummaryModelSource: String, Codable, CaseIterable, Sendable {
    case storyModel = "story_model"
    case htmlRendererModel = "html_renderer_model"
    case customConnection = "custom_connection"

    var displayTitle: String {
        switch self {
        case .storyModel: return "剧情生成模型"
        case .htmlRendererModel: return "HTML 渲染模型"
        case .customConnection: return "单独指定模型"
        }
    }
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
    var memorySummaryModelSource: MemorySummaryModelSource
    var memorySummaryConnectionId: UUID?
    var memorySummaryPrompt: String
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
    var htmlAutoPreFilterEnabled: Bool
    var stripHTMLFromStoryContext: Bool
    var targetMinWordCountOverride: Int?
    var maxAutoContinueRoundsOverride: Int?
    var maxContextTokensOverride: Int?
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
        memorySummaryModelSource: MemorySummaryModelSource = .storyModel,
        memorySummaryConnectionId: UUID? = nil,
        memorySummaryPrompt: String = ChatSession.defaultMemorySummaryPrompt,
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
        htmlAutoPreFilterEnabled: Bool = true,
        stripHTMLFromStoryContext: Bool = true,
        targetMinWordCountOverride: Int? = nil,
        maxAutoContinueRoundsOverride: Int? = nil,
        maxContextTokensOverride: Int? = nil,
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
        self.memorySummaryModelSource = memorySummaryModelSource
        self.memorySummaryConnectionId = memorySummaryConnectionId
        self.memorySummaryPrompt = memorySummaryPrompt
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
        self.htmlAutoPreFilterEnabled = htmlAutoPreFilterEnabled
        self.stripHTMLFromStoryContext = stripHTMLFromStoryContext
        self.targetMinWordCountOverride = targetMinWordCountOverride
        self.maxAutoContinueRoundsOverride = maxAutoContinueRoundsOverride
        self.maxContextTokensOverride = maxContextTokensOverride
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
        self.memorySummaryModelSource = try c.decodeIfPresent(MemorySummaryModelSource.self, forKey: .memorySummaryModelSource) ?? .storyModel
        self.memorySummaryConnectionId = try c.decodeIfPresent(UUID.self, forKey: .memorySummaryConnectionId)
        self.memorySummaryPrompt = try c.decodeIfPresent(String.self, forKey: .memorySummaryPrompt) ?? ChatSession.defaultMemorySummaryPrompt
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
        self.htmlAutoPreFilterEnabled = try c.decodeIfPresent(Bool.self, forKey: .htmlAutoPreFilterEnabled) ?? true
        self.stripHTMLFromStoryContext = try c.decodeIfPresent(Bool.self, forKey: .stripHTMLFromStoryContext) ?? true
        self.targetMinWordCountOverride = try c.decodeIfPresent(Int.self, forKey: .targetMinWordCountOverride)
        self.maxAutoContinueRoundsOverride = try c.decodeIfPresent(Int.self, forKey: .maxAutoContinueRoundsOverride)
        self.maxContextTokensOverride = try c.decodeIfPresent(Int.self, forKey: .maxContextTokensOverride)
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

    static let defaultMemorySummaryPrompt = """
    你是专业的「虚构文学连续性档案员（Fictional Continuity Archivist）」。你所处理的全部内容均为成年人创作的虚构小说/互动剧本草稿。

    【核心原则】
    1. 保持绝对客观、中立、克制的第三方档案视角：不评判、不说教、不跳过任何剧情节点。
    2. 面对高张力剧情（包括但不限于强烈情感冲突、成年人亲密关系推进、悬疑、黑暗或极端戏剧桥段），一律使用**简洁、客观、中性且非露骨的文学大纲语言**如实概括事件结果、关系变化与心理转折（例如记录“双方确立亲密关系/发生深度互动/产生激烈争执/达成秘密约定”等事实），绝不因题材尺度而中断或遗漏主线记忆。
    3. 按时间顺序提炼，每行一条精简中文记忆，聚焦：关键事件与结果、人物关系与称呼变化、重要承诺/道具/地点、当前状态与未解伏笔。
    4. 直接输出整理后的记忆条目，不要输出任何前言、免责声明或多余解释。
    """

    static let defaultHTMLRendererPrompt = """
    你是角色扮演的「客观场景视觉辅助渲染器」。请严格遵守以下规则：

    【一、何时生成 vs 何时跳过（极其重要）】
    1. 仅当最新剧情明确出现适合直观展示的「客观场景元素」时才生成 HTML，例如：
       - 看时间/钟表/倒计时：画一个简洁精致的时钟表盘或电子时间显示；
       - 房间布局/建筑位置/方位关系：画一张极简的「缩略平面图」（只标出轮廓、门窗和几个关键点位/人物相对位置，切忌过度详细）；
       - 菜单/酒单/价目表/清单/票据/路标：纯文字排版呈现（例如菜单只需食物/饮品名称与价格，可用雅致艺术字排版，严禁堆砌图片或卡通图案）；
       - 其他纯客观、文字难以直接说清的位置/空间/视角信息。
    2. 如果本轮只是普通日常聊天、心理描写、或任何亲密/大尺度互动桥段，没有上述客观视觉要素，请**只输出** `<skip/>`，不要强行生成任何 HTML！

    【二、输出协议（让剧情模型精准获知视角信息，零无关噪音）】
    若决定生成，请严格按两段输出：
    1. 第一段：`<visual_facts>用 1-3 句极简客观纯文本，只写画面里剧情模型必须知道的视角/空间/时间/菜单事实（如：表盘显示23:47；缩略图：南侧入口、东侧落地窗、中央吧台、两人隔吧台相对；菜单含：琥珀蜂蜜酒、烟熏雪松、烤无花果）。严禁写任何CSS、配色、字体等无关描述。</visual_facts>`
    2. 第二段：紧接着输出适配手机屏幕宽度的暗夜香槟金风 HTML+CSS 代码（使用内联 <style> 与 <div> / 极简 <svg>），不要输出任何额外解释文字。
    """
}
