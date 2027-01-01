import Foundation

enum MessageRole: String, Codable, Sendable {
    case system
    case user
    case assistant
}

enum CharacterLifeStatus: String, Codable, CaseIterable, Hashable, Sendable {
    case alive = "alive"
    case unconscious = "unconscious"
    case dead = "dead"
    case muted = "muted"

    var displayTitle: String {
        switch self {
        case .alive: return "存活"
        case .unconscious: return "昏迷"
        case .dead: return "死亡"
        case .muted: return "禁言"
        }
    }

    var systemIcon: String {
        switch self {
        case .alive: return "checkmark.circle.fill"
        case .unconscious: return "zzz"
        case .dead: return "xmark.octagon.fill"
        case .muted: return "speaker.slash.fill"
        }
    }

    var canSpeak: Bool {
        self == .alive
    }
}

enum ChatMode: String, Codable, CaseIterable, Hashable, Sendable {
    case single = "single"
    case group = "group"

    var displayTitle: String {
        switch self {
        case .single: return "单人对话"
        case .group: return "多角色群聊"
        }
    }
}

enum GroupSpeakingMode: String, Codable, CaseIterable, Hashable, Sendable {
    case directorAuto = "director_auto"
    case manualOnly = "manual_only"
    case roundRobin = "round_robin"

    var displayTitle: String {
        switch self {
        case .directorAuto: return "导演自动编排"
        case .manualOnly: return "仅手动点名"
        case .roundRobin: return "按序轮流发言"
        }
    }
}

enum NarrativePOV: String, Codable, CaseIterable, Hashable, Sendable {
    case firstPerson = "first_person"
    case thirdPersonLimited = "third_person_limited"
    case followPreset = "follow_preset"

    var displayTitle: String {
        switch self {
        case .firstPerson: return "第一人称（我 / 你）"
        case .thirdPersonLimited: return "第三人称限知（她 / 他）"
        case .followPreset: return "跟随角色卡/预设"
        }
    }
}

struct CharacterRuntimeSnapshot: Codable, Hashable, Sendable {
    var status: CharacterLifeStatus
    var currentScene: String
    var isActive: Bool

    init(status: CharacterLifeStatus = .alive, currentScene: String = "default", isActive: Bool = true) {
        self.status = status
        self.currentScene = currentScene
        self.isActive = isActive
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.status = try c.decodeIfPresent(CharacterLifeStatus.self, forKey: .status) ?? .alive
        self.currentScene = try c.decodeIfPresent(String.self, forKey: .currentScene) ?? "default"
        self.isActive = try c.decodeIfPresent(Bool.self, forKey: .isActive) ?? true
    }
}

struct SessionStateSnapshot: Codable, Hashable, Sendable {
    var characters: [String: CharacterRuntimeSnapshot]
    var userCurrentScene: String
    var chatVariables: [String: String]

    init(
        characters: [String: CharacterRuntimeSnapshot] = [:],
        userCurrentScene: String = "default",
        chatVariables: [String: String] = [:]
    ) {
        self.characters = characters
        self.userCurrentScene = userCurrentScene.isEmpty ? "default" : userCurrentScene
        self.chatVariables = chatVariables
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.characters = try c.decodeIfPresent([String: CharacterRuntimeSnapshot].self, forKey: .characters) ?? [:]
        let scene = try c.decodeIfPresent(String.self, forKey: .userCurrentScene) ?? "default"
        self.userCurrentScene = scene.isEmpty ? "default" : scene
        self.chatVariables = try c.decodeIfPresent([String: String].self, forKey: .chatVariables) ?? [:]
    }
}

struct MemorySummaryRecord: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var sourceMsgId: UUID?
    var content: String
    var createdAt: Date

    init(
        id: UUID = UUID(),
        sourceMsgId: UUID? = nil,
        content: String,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.sourceMsgId = sourceMsgId
        self.content = content
        self.createdAt = createdAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.sourceMsgId = try c.decodeIfPresent(UUID.self, forKey: .sourceMsgId)
        self.content = try c.decodeIfPresent(String.self, forKey: .content) ?? ""
        self.createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
    }
}

struct RewindResult: Equatable, Sendable {
    let deletedMessageIds: [UUID]
    let deletedMemoryCount: Int
    let snapshotMissing: Bool
    let restoredToInitial: Bool

    static let empty = RewindResult(deletedMessageIds: [], deletedMemoryCount: 0, snapshotMissing: false, restoredToInitial: false)
}

struct SessionCharacterState: Identifiable, Codable, Hashable, Sendable {
    var id: UUID { characterId }
    var characterId: UUID
    var status: CharacterLifeStatus
    var currentScene: String
    var isActive: Bool
    var lastStatusReason: String

    init(
        characterId: UUID,
        status: CharacterLifeStatus = .alive,
        currentScene: String = "default",
        isActive: Bool = true,
        lastStatusReason: String = ""
    ) {
        self.characterId = characterId
        self.status = status
        self.currentScene = currentScene
        self.isActive = isActive
        self.lastStatusReason = lastStatusReason
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.characterId = try c.decode(UUID.self, forKey: .characterId)
        self.status = try c.decodeIfPresent(CharacterLifeStatus.self, forKey: .status) ?? .alive
        self.currentScene = try c.decodeIfPresent(String.self, forKey: .currentScene) ?? "default"
        self.isActive = try c.decodeIfPresent(Bool.self, forKey: .isActive) ?? true
        self.lastStatusReason = try c.decodeIfPresent(String.self, forKey: .lastStatusReason) ?? ""
    }

    var snapshot: CharacterRuntimeSnapshot {
        CharacterRuntimeSnapshot(status: status, currentScene: currentScene, isActive: isActive)
    }
}

struct ChatMessage: Identifiable, Codable, Hashable, Sendable {
    var isBookmarked = false
    var id: UUID
    var parentId: UUID?
    var role: MessageRole
    var senderId: String
    var senderName: String
    var speakerCharacterId: UUID?
    var sceneId: String
    var swipes: [String]
    var currentSwipeIndex: Int
    var reasoningSwipes: [String]
    var privateThoughtSwipes: [String]
    var renderedHTMLSwipes: [String]
    var stateDigestSwipes: [String]
    var visibleTo: [String]
    var stateSnapshotSwipes: [SessionStateSnapshot?]
    // Private continuity deltas for committed scene nodes only. Never project as dialogue or chat variables.
    var directorFacts: [String: String]?
    var cognition: CognitionEdit? = nil
    var revisedUserTurn: Bool? = nil
    var promptContentOverride: String?
    var imageFileNames: [String]
    // Reader-only scene art belongs to a specific candidate. Only imageFileNames goes to the model.
    var sceneArt: [String: [String]] = [:]
    var sceneFiles: [String] { sceneArt[String(currentSwipeIndex)] ?? [] }
    var createdAt: Date
    var isHiddenFromPrompt: Bool

    init(
        id: UUID = UUID(),
        parentId: UUID? = nil,
        role: MessageRole,
        senderId: String? = nil,
        senderName: String,
        speakerCharacterId: UUID? = nil,
        sceneId: String = "default",
        content: String,
        swipes: [String]? = nil,
        currentSwipeIndex: Int = 0,
        reasoning: String = "",
        privateThought: String = "",
        renderedHTML: String = "",
        stateDigest: String = "",
        visibleTo: [String] = [],
        stateSnapshot: SessionStateSnapshot? = nil,
        promptContentOverride: String? = nil,
        imageFileNames: [String] = [],
        createdAt: Date = Date(),
        isHiddenFromPrompt: Bool = false
    ) {
        self.id = id
        self.parentId = parentId
        self.role = role
        if let sid = senderId, !sid.isEmpty {
            self.senderId = sid
        } else if role == .user {
            self.senderId = "user"
        } else if role == .system {
            self.senderId = "system"
        } else {
            self.senderId = speakerCharacterId?.uuidString ?? "assistant"
        }
        self.senderName = senderName
        self.speakerCharacterId = speakerCharacterId
        self.sceneId = sceneId.isEmpty ? "default" : sceneId
        let resolvedSwipes = (swipes?.isEmpty == false) ? swipes! : [content]
        self.swipes = resolvedSwipes
        self.currentSwipeIndex = min(max(0, currentSwipeIndex), max(0, resolvedSwipes.count - 1))

        var reasons = Array(repeating: "", count: resolvedSwipes.count)
        var thoughts = Array(repeating: "", count: resolvedSwipes.count)
        var htmls = Array(repeating: "", count: resolvedSwipes.count)
        var digests = Array(repeating: "", count: resolvedSwipes.count)
        var snaps: [SessionStateSnapshot?] = Array(repeating: nil, count: resolvedSwipes.count)
        if !resolvedSwipes.isEmpty {
            reasons[self.currentSwipeIndex] = reasoning
            thoughts[self.currentSwipeIndex] = privateThought
            htmls[self.currentSwipeIndex] = renderedHTML
            digests[self.currentSwipeIndex] = stateDigest
            snaps[self.currentSwipeIndex] = stateSnapshot
        }
        self.reasoningSwipes = reasons
        self.privateThoughtSwipes = thoughts
        self.renderedHTMLSwipes = htmls
        self.stateDigestSwipes = digests
        self.visibleTo = visibleTo
        self.stateSnapshotSwipes = snaps
        self.promptContentOverride = promptContentOverride
        self.imageFileNames = imageFileNames
        self.createdAt = createdAt
        self.isHiddenFromPrompt = isHiddenFromPrompt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.parentId = try c.decodeIfPresent(UUID.self, forKey: .parentId)
        self.cognition = try c.decodeIfPresent(CognitionEdit.self, forKey: .cognition)
        self.isBookmarked = try c.decodeIfPresent(Bool.self, forKey: .isBookmarked) ?? false
        self.directorFacts = try c.decodeIfPresent([String: String].self, forKey: .directorFacts)
        let decodedRole = try c.decodeIfPresent(MessageRole.self, forKey: .role) ?? .assistant
        self.role = decodedRole
        self.senderName = try c.decodeIfPresent(String.self, forKey: .senderName) ?? ""
        let decodedSpeaker = try c.decodeIfPresent(UUID.self, forKey: .speakerCharacterId)
        self.speakerCharacterId = decodedSpeaker
        if let explicitSenderId = try c.decodeIfPresent(String.self, forKey: .senderId), !explicitSenderId.isEmpty {
            self.senderId = explicitSenderId
        } else if decodedRole == .user {
            self.senderId = "user"
        } else if decodedRole == .system {
            self.senderId = "system"
        } else {
            self.senderId = decodedSpeaker?.uuidString ?? "assistant"
        }
        self.sceneId = try c.decodeIfPresent(String.self, forKey: .sceneId) ?? "default"

        let decodedSwipes = try c.decodeIfPresent([String].self, forKey: .swipes) ?? [""]
        self.swipes = decodedSwipes.isEmpty ? [""] : decodedSwipes
        let idx = try c.decodeIfPresent(Int.self, forKey: .currentSwipeIndex) ?? 0
        self.currentSwipeIndex = min(max(0, idx), max(0, self.swipes.count - 1))

        var reasons = try c.decodeIfPresent([String].self, forKey: .reasoningSwipes) ?? []
        while reasons.count < self.swipes.count { reasons.append("") }
        self.reasoningSwipes = reasons

        var thoughts = try c.decodeIfPresent([String].self, forKey: .privateThoughtSwipes) ?? []
        while thoughts.count < self.swipes.count { thoughts.append("") }
        self.privateThoughtSwipes = thoughts

        var htmls = try c.decodeIfPresent([String].self, forKey: .renderedHTMLSwipes) ?? []
        while htmls.count < self.swipes.count { htmls.append("") }
        self.renderedHTMLSwipes = htmls

        var digests = try c.decodeIfPresent([String].self, forKey: .stateDigestSwipes) ?? []
        while digests.count < self.swipes.count { digests.append("") }
        self.stateDigestSwipes = digests

        self.visibleTo = try c.decodeIfPresent([String].self, forKey: .visibleTo) ?? []

        var snaps = (try? c.decodeIfPresent([SessionStateSnapshot?].self, forKey: .stateSnapshotSwipes)) ?? []
        while snaps.count < self.swipes.count { snaps.append(nil) }
        self.stateSnapshotSwipes = snaps
        self.revisedUserTurn = try c.decodeIfPresent(Bool.self, forKey: .revisedUserTurn)
        self.promptContentOverride = try c.decodeIfPresent(String.self, forKey: .promptContentOverride)

        self.imageFileNames = try c.decodeIfPresent([String].self, forKey: .imageFileNames) ?? []
        self.sceneArt = try c.decodeIfPresent([String: [String]].self, forKey: .sceneArt) ?? [:]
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
                privateThoughtSwipes = [""]
                renderedHTMLSwipes = [""]
                stateDigestSwipes = [""]
                sceneArt = [:]
                stateSnapshotSwipes = [nil]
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
            while reasoningSwipes.count < max(1, swipes.count) { reasoningSwipes.append("") }
            let idx = min(max(0, currentSwipeIndex), reasoningSwipes.count - 1)
            reasoningSwipes[idx] = newValue
        }
    }

    var privateThought: String {
        get {
            guard privateThoughtSwipes.indices.contains(currentSwipeIndex) else { return "" }
            return privateThoughtSwipes[currentSwipeIndex]
        }
        set {
            while privateThoughtSwipes.count < max(1, swipes.count) { privateThoughtSwipes.append("") }
            let idx = min(max(0, currentSwipeIndex), privateThoughtSwipes.count - 1)
            privateThoughtSwipes[idx] = newValue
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

    var stateSnapshot: SessionStateSnapshot? {
        get {
            guard stateSnapshotSwipes.indices.contains(currentSwipeIndex) else { return nil }
            return stateSnapshotSwipes[currentSwipeIndex]
        }
        set {
            while stateSnapshotSwipes.count < max(1, swipes.count) { stateSnapshotSwipes.append(nil) }
            let idx = min(max(0, currentSwipeIndex), stateSnapshotSwipes.count - 1)
            stateSnapshotSwipes[idx] = newValue
        }
    }

    mutating func appendSwipe(_ text: String, reasoning: String = "", privateThought: String = "") {
        swipes.append(text)
        while reasoningSwipes.count < swipes.count - 1 { reasoningSwipes.append("") }
        reasoningSwipes.append(reasoning)
        while privateThoughtSwipes.count < swipes.count - 1 { privateThoughtSwipes.append("") }
        privateThoughtSwipes.append(privateThought)
        while renderedHTMLSwipes.count < swipes.count - 1 { renderedHTMLSwipes.append("") }
        renderedHTMLSwipes.append("")
        while stateDigestSwipes.count < swipes.count - 1 { stateDigestSwipes.append("") }
        stateDigestSwipes.append("")
        while stateSnapshotSwipes.count < swipes.count - 1 { stateSnapshotSwipes.append(nil) }
        stateSnapshotSwipes.append(nil)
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
    var lockedVersionIds: [String: UUID]?
    var isGroupChat: Bool
    var chatMode: ChatMode
    var speakingMode: GroupSpeakingMode
    var narrativePOV: NarrativePOV
    var maxAutoTurns: Int
    var directorConnectionId: UUID?
    var godMode = false
    var observing: Bool { godMode && (isGroupChat || chatMode == .group || characterIds.count > 1) }
    var userCurrentScene: String
    var knownScenes: [String]
    var sessionCharacters: [SessionCharacterState]
    var initialStateSnapshot: SessionStateSnapshot?
    var messages: [ChatMessage]
    var activeLeafMessageId: UUID?
    var presetId: UUID?
    var apiConnectionId: UUID?
    var apiRouteId: UUID?
    var personaId: UUID?
    var themeId: UUID?
    private(set) var instantChat = false
    var deviceTimeEnabled = false
    var interactiveChoiceMode = false
    var attachedLorebookIds: [UUID]
    var attachedRegexIds: [UUID]?
    var longMemoryEnabled: Bool
    var firstSummaryTurn: Int?
    var autoSummaryInterval: Int
    var memorySummaryModelSource: MemorySummaryModelSource
    var memorySummaryConnectionId: UUID?
    var memorySummaryPrompt: String
    var memorySummary: String
    var memoryRecords: [MemorySummaryRecord]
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
        lockedVersionIds: [String: UUID]? = nil,
        isGroupChat: Bool = false,
        chatMode: ChatMode? = nil,
        speakingMode: GroupSpeakingMode = .directorAuto,
        narrativePOV: NarrativePOV = .firstPerson,
        maxAutoTurns: Int = 3,
        directorConnectionId: UUID? = nil,
        userCurrentScene: String = "default",
        knownScenes: [String] = ["default"],
        sessionCharacters: [SessionCharacterState]? = nil,
        initialStateSnapshot: SessionStateSnapshot? = nil,
        messages: [ChatMessage] = [],
        activeLeafMessageId: UUID? = nil,
        presetId: UUID? = nil,
        apiConnectionId: UUID? = nil,
        apiRouteId: UUID? = nil,
        personaId: UUID? = nil,
        themeId: UUID? = nil,
        instantChat: Bool = false,
        attachedLorebookIds: [UUID] = [],
        attachedRegexIds: [UUID]? = nil,
        longMemoryEnabled: Bool = true,
        firstSummaryTurn: Int? = nil,
        autoSummaryInterval: Int = 10,
        memorySummaryModelSource: MemorySummaryModelSource = .storyModel,
        memorySummaryConnectionId: UUID? = nil,
        memorySummaryPrompt: String = ChatSession.defaultMemorySummaryPrompt,
        memorySummary: String = "",
        memoryRecords: [MemorySummaryRecord] = [],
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
        self.lockedVersionIds = lockedVersionIds
        let resolvedGroup = isGroupChat || (chatMode == .group) || characterIds.count > 1
        self.isGroupChat = resolvedGroup
        self.chatMode = chatMode ?? (resolvedGroup ? .group : .single)
        self.speakingMode = speakingMode
        self.narrativePOV = narrativePOV
        self.maxAutoTurns = max(1, min(10, maxAutoTurns))
        self.directorConnectionId = directorConnectionId
        let resolvedScene = userCurrentScene.isEmpty ? "default" : userCurrentScene
        self.userCurrentScene = resolvedScene
        self.knownScenes = knownScenes.isEmpty ? [resolvedScene] : knownScenes
        self.sessionCharacters = sessionCharacters ?? characterIds.map { SessionCharacterState(characterId: $0, status: .alive, currentScene: resolvedScene, isActive: true) }
        self.initialStateSnapshot = initialStateSnapshot
        self.messages = messages
        self.activeLeafMessageId = activeLeafMessageId ?? messages.last?.id
        self.presetId = presetId
        self.apiConnectionId = apiConnectionId
        self.apiRouteId = apiRouteId
        self.personaId = personaId
        self.themeId = themeId
        self.instantChat = instantChat
        self.attachedLorebookIds = attachedLorebookIds
        self.attachedRegexIds = attachedRegexIds
        self.longMemoryEnabled = longMemoryEnabled
        self.firstSummaryTurn = firstSummaryTurn
        self.autoSummaryInterval = autoSummaryInterval
        self.memorySummaryModelSource = memorySummaryModelSource
        self.memorySummaryConnectionId = memorySummaryConnectionId
        self.memorySummaryPrompt = memorySummaryPrompt
        self.memorySummary = memorySummary
        self.memoryRecords = memoryRecords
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
        self.ensureTreeAndStatesInitialized()
        if self.initialStateSnapshot == nil {
            self.initialStateSnapshot = self.captureCurrentStateSnapshot()
        }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.title = try c.decodeIfPresent(String.self, forKey: .title) ?? "新对话"
        self.lockedVersionIds = try c.decodeIfPresent([String: UUID].self, forKey: .lockedVersionIds)
        self.characterIds = try c.decodeIfPresent([UUID].self, forKey: .characterIds) ?? []
        let decodedGroup = try c.decodeIfPresent(Bool.self, forKey: .isGroupChat) ?? (self.characterIds.count > 1)
        self.isGroupChat = decodedGroup
        self.chatMode = try c.decodeIfPresent(ChatMode.self, forKey: .chatMode) ?? (decodedGroup ? .group : .single)
        self.speakingMode = try c.decodeIfPresent(GroupSpeakingMode.self, forKey: .speakingMode) ?? .directorAuto
        self.narrativePOV = try c.decodeIfPresent(NarrativePOV.self, forKey: .narrativePOV) ?? .firstPerson
        self.maxAutoTurns = max(1, min(10, try c.decodeIfPresent(Int.self, forKey: .maxAutoTurns) ?? 3))
        self.godMode = try c.decodeIfPresent(Bool.self, forKey: .godMode) ?? false
        self.directorConnectionId = try c.decodeIfPresent(UUID.self, forKey: .directorConnectionId)
        self.userCurrentScene = try c.decodeIfPresent(String.self, forKey: .userCurrentScene) ?? "default"
        self.knownScenes = try c.decodeIfPresent([String].self, forKey: .knownScenes) ?? ["default"]
        self.sessionCharacters = try c.decodeIfPresent([SessionCharacterState].self, forKey: .sessionCharacters) ?? []
        self.initialStateSnapshot = try c.decodeIfPresent(SessionStateSnapshot.self, forKey: .initialStateSnapshot)
        self.messages = try c.decodeIfPresent([ChatMessage].self, forKey: .messages) ?? []
        var messageIDs = Set<UUID>()
        for message in messages where !messageIDs.insert(message.id).inserted {
            throw DecodingError.dataCorruptedError(forKey: .messages, in: c, debugDescription: "消息 ID 重复")
        }
        self.activeLeafMessageId = try c.decodeIfPresent(UUID.self, forKey: .activeLeafMessageId)
        self.presetId = try c.decodeIfPresent(UUID.self, forKey: .presetId)
        self.apiConnectionId = try c.decodeIfPresent(UUID.self, forKey: .apiConnectionId)
        self.apiRouteId = try c.decodeIfPresent(UUID.self, forKey: .apiRouteId)
        self.personaId = try c.decodeIfPresent(UUID.self, forKey: .personaId)
        self.themeId = try c.decodeIfPresent(UUID.self, forKey: .themeId)
        self.instantChat = try c.decodeIfPresent(Bool.self, forKey: .instantChat) ?? false
        self.deviceTimeEnabled = try c.decodeIfPresent(Bool.self, forKey: .deviceTimeEnabled) ?? false
        self.interactiveChoiceMode = try c.decodeIfPresent(Bool.self, forKey: .interactiveChoiceMode) ?? false
        self.attachedLorebookIds = try c.decodeIfPresent([UUID].self, forKey: .attachedLorebookIds) ?? []
        self.attachedRegexIds = try c.decodeIfPresent([UUID].self, forKey: .attachedRegexIds)
        self.longMemoryEnabled = try c.decodeIfPresent(Bool.self, forKey: .longMemoryEnabled) ?? true
        self.firstSummaryTurn = try c.decodeIfPresent(Int.self, forKey: .firstSummaryTurn)
        self.autoSummaryInterval = try c.decodeIfPresent(Int.self, forKey: .autoSummaryInterval) ?? 10
        self.memorySummaryModelSource = try c.decodeIfPresent(MemorySummaryModelSource.self, forKey: .memorySummaryModelSource) ?? .storyModel
        self.memorySummaryConnectionId = try c.decodeIfPresent(UUID.self, forKey: .memorySummaryConnectionId)
        self.memorySummaryPrompt = try c.decodeIfPresent(String.self, forKey: .memorySummaryPrompt) ?? ChatSession.defaultMemorySummaryPrompt
        self.memorySummary = try c.decodeIfPresent(String.self, forKey: .memorySummary) ?? ""
        self.memoryRecords = try c.decodeIfPresent([MemorySummaryRecord].self, forKey: .memoryRecords) ?? []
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
        self.ensureTreeAndStatesInitialized()
    }

    // MARK: - Single-Stream Message Tree & State Consistency

    /// Seamlessly migrates legacy linear arrays into a parent_id tree and ensures every character has runtime state.
    mutating func ensureTreeAndStatesInitialized() {
        // Ensure character states exist for all session characters
        var existingByCharId: [UUID: SessionCharacterState] = [:]
        for st in sessionCharacters {
            existingByCharId[st.characterId] = st
        }
        var syncedStates: [SessionCharacterState] = []
        for cid in characterIds {
            if let existing = existingByCharId[cid] {
                syncedStates.append(existing)
            } else {
                syncedStates.append(SessionCharacterState(characterId: cid, status: .alive, currentScene: userCurrentScene, isActive: true))
            }
        }
        sessionCharacters = syncedStates

        if !knownScenes.contains(userCurrentScene) && userCurrentScene != Self.offStageSceneId {
            knownScenes.append(userCurrentScene)
        }
        knownScenes.removeAll { $0 == Self.offStageSceneId }
        for st in sessionCharacters where st.currentScene != Self.offStageSceneId && !knownScenes.contains(st.currentScene) {
            knownScenes.append(st.currentScene)
        }

        // Link legacy linear messages (where multiple messages have parentId == nil) into a proper chain
        if messages.count > 1 && messages.dropFirst().allSatisfy({ $0.parentId == nil && $0.revisedUserTurn != true }) {
            for idx in 1..<messages.count {
                messages[idx].parentId = messages[idx - 1].id
            }
        }

        // Normalize senderId for assistant messages if missing speakerCharacterId in single chat
        let allParticipantIds = ["user"] + characterIds.map(\.uuidString)
        for idx in messages.indices {
            if messages[idx].role == .assistant && messages[idx].speakerCharacterId == nil, let primary = characterIds.first {
                messages[idx].speakerCharacterId = primary
                if messages[idx].senderId == "assistant" {
                    messages[idx].senderId = primary.uuidString
                }
            }
            if messages[idx].visibleTo.isEmpty {
                messages[idx].visibleTo = allParticipantIds
            }
        }

        if let leaf = activeLeafMessageId, messages.contains(where: { $0.id == leaf }) {
            // valid leaf
        } else {
            activeLeafMessageId = messages.last?.id
        }
    }

    /// Walks up `parentId` from `activeLeafMessageId` to root, yielding the exact active branch in chronological order.
    func activeBranchIndices() -> [Int] {
        guard !messages.isEmpty else { return [] }
        var byId = [UUID: Int]()
        byId.reserveCapacity(messages.count)
        for index in messages.indices { byId[messages[index].id] = index }
        let startId = activeLeafMessageId ?? messages.last?.id
        guard let leafId = startId, byId[leafId] != nil else {
            return Array(messages.indices)
        }

        var path: [Int] = []
        var cursor: UUID? = leafId
        while let cid = cursor, let node = byId.removeValue(forKey: cid) {
            path.append(node)
            cursor = messages[node].parentId
        }
        path.reverse()
        return path
    }

    func activeBranchMessages() -> [ChatMessage] {
        activeBranchIndices().map { messages[$0] }
    }

    /// Returns all sibling message nodes sharing the same parentId (for in-session tree branch switching).
    func siblingBranches(of messageId: UUID) -> [ChatMessage] {
        guard let target = messages.first(where: { $0.id == messageId }) else { return [] }
        return messages
            .filter { $0.parentId == target.parentId }
            .sorted { $0.createdAt < $1.createdAt }
    }

    /// O(N) lookup map of parentId -> ordered sibling message IDs (eliminates O(N^2) scans during ChatRoomView rendering).
    func siblingIdMapByParent() -> [UUID?: [UUID]] {
        var grouped: [UUID?: [ChatMessage]] = [:]
        for msg in messages {
            grouped[msg.parentId, default: []].append(msg)
        }
        var result: [UUID?: [UUID]] = [:]
        result.reserveCapacity(grouped.count)
        for (parent, list) in grouped {
            if list.count > 1 {
                result[parent] = list.sorted { $0.createdAt < $1.createdAt }.map(\.id)
            } else if let single = list.first {
                result[parent] = [single.id]
            }
        }
        return result
    }

    /// Switches active branch to the given node (advancing to its newest descendant leaf) and rolls back all character states.
    mutating func switchBranch(toNodeId nodeId: UUID) {
        guard messages.contains(where: { $0.id == nodeId }) else { return }
        // Descend along the latest child until reaching a leaf
        var current = nodeId
        var visited = Set<UUID>([nodeId])
        while true {
            let children = messages
                .filter { $0.parentId == current && !visited.contains($0.id) }
                .sorted { $0.createdAt < $1.createdAt }
            guard let next = children.last else { break }
            visited.insert(next.id)
            current = next.id
        }
        activeLeafMessageId = current
        syncStatesFromActiveBranch()
    }

    /// Applies a verified `SessionStateSnapshot` back onto live character states, scene, and single/group chat variables.
    mutating func applyStateSnapshot(_ snapshot: SessionStateSnapshot) {
        userCurrentScene = snapshot.userCurrentScene
        if !knownScenes.contains(userCurrentScene) {
            knownScenes.append(userCurrentScene)
        }
        chatVariables = snapshot.chatVariables
        for idx in sessionCharacters.indices {
            let key = sessionCharacters[idx].characterId.uuidString
            if let saved = snapshot.characters[key] {
                sessionCharacters[idx].status = saved.status
                sessionCharacters[idx].currentScene = saved.currentScene
                sessionCharacters[idx].isActive = saved.isActive
                if saved.currentScene != Self.offStageSceneId && !knownScenes.contains(saved.currentScene) {
                    knownScenes.append(saved.currentScene)
                }
            } else {
                // Character had NOT joined the session yet at this historical snapshot -> put off-stage
                sessionCharacters[idx].status = .alive
                sessionCharacters[idx].currentScene = Self.offStageSceneId
                sessionCharacters[idx].isActive = true
                sessionCharacters[idx].lastStatusReason = "该楼层时尚未入场"
            }
        }
    }

    /// Reconstructs exact character runtime states & chatVariables from the active leaf's snapshot (or initial snapshot when empty).
    /// Returns `true` when the target node has NO snapshot (legacy archive fallback — live state is left untouched).
    @discardableResult
    mutating func syncStatesFromActiveBranch() -> Bool {
        let branch = activeBranchMessages()
        guard let leaf = branch.last else {
            if let initSnap = initialStateSnapshot {
                applyStateSnapshot(initSnap)
                return false
            }
            return true
        }
        if let snap = leaf.stateSnapshot {
            applyStateSnapshot(snap)
            return false
        }
        // Legacy archive fallback: target message lacks a snapshot -> skip overwriting live state and notify caller
        return true
    }

    func captureCurrentStateSnapshot() -> SessionStateSnapshot {
        var map: [String: CharacterRuntimeSnapshot] = [:]
        for st in sessionCharacters {
            map[st.characterId.uuidString] = st.snapshot
        }
        return SessionStateSnapshot(
            characters: map,
            userCurrentScene: userCurrentScene,
            chatVariables: chatVariables
        )
    }

    /// Appends a source-tracked memory summary record and updates the active `memorySummary` view.
    mutating func recordMemorySummary(_ content: String, sourceMsgId: UUID?) {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        memoryRecords.append(MemorySummaryRecord(sourceMsgId: sourceMsgId, content: trimmed))
        memorySummary = trimmed
        updatedAt = Date()
    }

    func characterState(for characterId: UUID) -> SessionCharacterState {
        sessionCharacters.first(where: { $0.characterId == characterId })
            ?? SessionCharacterState(characterId: characterId, status: .alive, currentScene: userCurrentScene, isActive: true)
    }

    static let offStageSceneId = "__offstage__"

    static func displayName(forScene scene: String) -> String {
        if scene == "default" { return "默认场景" }
        if scene == offStageSceneId { return "场外（未入场）" }
        return scene
    }

    static func normalizeSceneInput(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        if lower == offStageSceneId || lower == "offstage" || lower == "off_stage"
            || trimmed == "场外" || trimmed == "场外（未入场）" || trimmed == "未入场" || trimmed == "不在场" {
            return offStageSceneId
        }
        if trimmed == "默认场景" || lower == "default" {
            return "default"
        }
        return trimmed
    }

    func presentCharacters(inScene scene: String? = nil) -> [SessionCharacterState] {
        let target = scene ?? userCurrentScene
        guard target != Self.offStageSceneId else { return [] }
        return sessionCharacters.filter { st in
            st.isActive && st.status == .alive && st.currentScene == target
        }
    }

    func sceneHeadcount(inScene scene: String? = nil) -> (characters: Int, includesUser: Bool, total: Int) {
        let target = scene ?? userCurrentScene
        let charCount = presentCharacters(inScene: target).count
        let hasUser = !observing && (userCurrentScene == target && target != Self.offStageSceneId)
        return (characters: charCount, includesUser: hasUser, total: charCount + (hasUser ? 1 : 0))
    }

    /// Returns true ONLY when `characterId` physically witnessed EVERY non-hidden branch message up to `upToMessageId`.
    /// Prevents global session `memorySummary` from leaking earlier turns to late-joining or previously off-scene characters.
    func hasWitnessedEntireBranchPrefix(characterId: UUID, upToMessageId: UUID?) -> Bool {
        let charKey = characterId.uuidString
        for msg in activeBranchMessages() {
            if !msg.isHiddenFromPrompt && msg.cognition == nil && !msg.visibleTo.contains(charKey) {
                return false
            }
            if msg.id == upToMessageId { return true }
        }
        return upToMessageId == nil
    }

    func visibleParticipantIds(inScene scene: String) -> [String] {
        var ids: [String] = ["user"]
        guard scene != Self.offStageSceneId else { return ids }
        for st in sessionCharacters {
            if st.isActive && st.status == .alive && st.currentScene == scene {
                ids.append(st.characterId.uuidString)
            }
        }
        return ids
    }

    /// Appends a new message node attached to the current active leaf and advances `activeLeafMessageId`.
    mutating func appendTreeMessage(_ message: ChatMessage, explicitParentId: UUID? = nil) {
        var node = message
        node.parentId = explicitParentId ?? activeLeafMessageId
        if node.stateSnapshot == nil {
            node.stateSnapshot = captureCurrentStateSnapshot()
        }
        messages.append(node)
        activeLeafMessageId = node.id
        updatedAt = Date()
    }

    /// Unified transactional Rewind:
    /// 1. Collects all deleted message IDs (either target+descendants or descendants-only).
    /// 2. Cascade-deletes derived `memoryRecords` whose `sourceMsgId` is in `deletedIds`, restoring `memorySummary`.
    /// 3. Deletes the message nodes and repositions `activeLeafMessageId`.
    /// 4. Restores live roster + scene + `chatVariables` from target's `stateSnapshot` (or `initialStateSnapshot` when empty; skips & sets `snapshotMissing` on legacy archives).
    @discardableResult
    mutating func rewindToMessage(targetMessageId: UUID, deleteTarget: Bool = true) -> RewindResult {
        guard let target = messages.first(where: { $0.id == targetMessageId }) else {
            return .empty
        }

        let newLeafId: UUID?
        var toRemove = Set<UUID>()
        if deleteTarget {
            toRemove.insert(targetMessageId)
            newLeafId = target.parentId
        } else {
            newLeafId = targetMessageId
            for m in messages where m.parentId == targetMessageId {
                toRemove.insert(m.id)
            }
        }

        // Collect full descendant subtree
        var changed = true
        while changed {
            changed = false
            for m in messages where !toRemove.contains(m.id) {
                if let pid = m.parentId, toRemove.contains(pid) {
                    toRemove.insert(m.id)
                    changed = true
                }
            }
        }

        // Cascade-delete derived memory summary records linked to any deleted message ID
        let beforeMemoryCount = memoryRecords.count
        if !toRemove.isEmpty {
            memoryRecords.removeAll { rec in
                guard let srcId = rec.sourceMsgId else { return false }
                return toRemove.contains(srcId)
            }
        }
        let deletedMemoryCount = beforeMemoryCount - memoryRecords.count
        if deletedMemoryCount > 0 {
            memorySummary = memoryRecords.last?.content ?? ""
        }

        // Remove messages and reposition active leaf
        messages.removeAll { toRemove.contains($0.id) }
        if let candidateLeaf = newLeafId, messages.contains(where: { $0.id == candidateLeaf }) {
            activeLeafMessageId = candidateLeaf
        } else if deleteTarget && newLeafId == nil {
            activeLeafMessageId = nil
        } else if let currentLeaf = activeLeafMessageId, !messages.contains(where: { $0.id == currentLeaf }) {
            activeLeafMessageId = messages.last?.id
        }

        let snapshotMissing = syncStatesFromActiveBranch()
        updatedAt = Date()

        return RewindResult(
            deletedMessageIds: Array(toRemove),
            deletedMemoryCount: deletedMemoryCount,
            snapshotMissing: snapshotMissing,
            restoredToInitial: activeBranchMessages().isEmpty
        )
    }

    /// Backward-compatible alias calling unified `rewindToMessage(targetMessageId:deleteTarget: true)`.
    mutating func deleteMessageAndSubtree(id: UUID) {
        _ = rewindToMessage(targetMessageId: id, deleteTarget: true)
    }

    var primaryCharacterId: UUID? {
        characterIds.first
    }

    var lastPreviewText: String {
        let leaf = activeLeafMessageId.flatMap { id in messages.last(where: { $0.id == id }) }
        guard let last = leaf ?? messages.last else { return "暂无消息" }
        let cleaned = String(last.content.prefix(160)).replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "（空白消息）" : cleaned
    }

    func computeStats(now: Date = Date()) -> ChatSessionStats {
        let branch = activeBranchMessages()
        let days = max(0, Calendar.current.dateComponents([.day], from: createdAt, to: now).day ?? 0)
        let chars = branch.reduce(0) { $0 + $1.content.count }
        return ChatSessionStats(companionDays: days, messageCount: branch.count, totalCharacters: chars)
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
    1. 仅当最新剧情或玩家请求明确出现适合直观展示的「客观场景元素」时才生成 HTML，例如：
       - 看时间/钟表/倒计时：画一个简洁精致的时钟表盘或电子时间显示；
       - 房间布局/建筑位置/方位关系：画一张极简的「缩略平面图」（只标出轮廓、门窗和几个关键点位/人物相对位置，切忌过度详细）；
       - 菜单/酒单/价目表/清单/票据/路标：纯文字排版呈现（例如菜单只需食物/饮品名称与价格，可用雅致艺术字排版，严禁堆砌图片或卡通图案）；
       - 玩家显式要求用 HTML 渲染/测试的卡片或面板。
    2. 如果本轮只是普通日常聊天、心理描写、或任何亲密/大尺度互动桥段，没有上述客观视觉要素，请**只输出** `<skip/>`，不要强行生成任何 HTML！

    【二、输出协议（让剧情模型精准获知视角信息，零无关噪音）】
    若决定生成，请严格按两段输出：
    1. 第一段：`<visual_facts>用 1-3 句极简客观纯文本，只写画面里剧情模型必须知道的视角/空间/时间/菜单事实（如：表盘显示23:47；缩略图：南侧入口、东侧落地窗、中央吧台、两人隔吧台相对；菜单含：琥珀蜂蜜酒、烟熏雪松、烤无花果）。严禁写任何CSS、配色、字体等无关描述。</visual_facts>`
    2. 第二段：紧接着输出适配手机屏幕宽度的暗夜香槟金风 HTML+CSS 代码（使用内联 <style> 与 <div> / 极简 <svg>），不要输出任何额外解释文字。
    """
}

extension ChatSession {
    // Keep the previous message and all descendants intact. Even a root turn can have siblings.
    @discardableResult
    mutating func reviseUserTurn(_ id: UUID, text: String) -> Bool {
        let branch = activeBranchMessages()
        guard let source = branch.first(where: { $0.id == id }), source.role == .user,
              source.content != text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !source.imageFileNames.isEmpty else { return false }
        let edited = ChatMessage(parentId: source.parentId, role: .user, senderId: source.senderId,
            senderName: source.senderName, sceneId: source.sceneId, content: text,
            visibleTo: source.visibleTo, stateSnapshot: source.stateSnapshot ?? branch.first(where: { $0.id == source.parentId })?.stateSnapshot ?? initialStateSnapshot,
            imageFileNames: source.imageFileNames)
        messages.append(edited)
        messages[messages.count - 1].revisedUserTurn = true
        activeLeafMessageId = edited.id
        syncStatesFromActiveBranch()
        updatedAt = Date()
        return true
    }

    mutating func prepareUserReply(_ id: UUID) -> ChatMessage? {
        guard !observing, let anchor = activeBranchMessages().first(where: { $0.id == id }),
              anchor.role == .user, !anchor.isHiddenFromPrompt else { return nil }
        if activeLeafMessageId != id {
            activeLeafMessageId = id
            syncStatesFromActiveBranch()
        }
        return anchor
    }

    // Only an empty placeholder can be rolled back. Keep the selected swipe and prefix on network loss.
    mutating func preserveInterruptedReply(_ id: UUID, prefix: String, raw: String) -> Bool {
        guard let index = messages.firstIndex(where: { $0.id == id && $0.role == .assistant }) else { return false }
        let body = RegexEngine.extractThinking(from: raw).visibleContent
        let current = messages[index].content
        let merged = AutoContinueMerger.merge(existing: prefix, continuation: body)
        let candidate = merged.count >= current.count ? merged : current
        guard candidate != prefix, !RegexEngine.storyDisplay(String(candidate.dropFirst(prefix.count))).isEmpty else { return false }
        messages[index].content = candidate
        if messages[index].stateSnapshot == nil { messages[index].stateSnapshot = captureCurrentStateSnapshot() }
        updatedAt = Date()
        return true
    }

    var branchMemorySummary: String {
        let branch = activeBranchMessages()
        guard branch.contains(where: { $0.revisedUserTurn == true }) ||
              memoryRecords.contains(where: { $0.content == memorySummary && $0.sourceMsgId != nil }) else {
            return memorySummary
        }
        let ids = Set(branch.map(\.id))
        return memoryRecords.last(where: { record in
            guard let source = record.sourceMsgId else { return false }
            return ids.contains(source)
        })?.content ?? ""
    }
}
