import Foundation

enum CharacterCardSpecVersion: String, Codable, Sendable {
    case v1 = "v1"
    case v2 = "v2"
    case v3 = "v3"
    case custom = "custom"

    var displayLabel: String {
        switch self {
        case .v1: return "CCv1"
        case .v2: return "CCv2"
        case .v3: return "CCv3"
        case .custom: return "自建"
        }
    }
}

struct CharacterAssetReference: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var type: String
    var name: String
    var ext: String
    var localFileName: String

    init(
        id: UUID = UUID(),
        type: String = "icon",
        name: String = "main",
        ext: String = "png",
        localFileName: String
    ) {
        self.id = id
        self.type = type
        self.name = name
        self.ext = ext
        self.localFileName = localFileName
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.type = try c.decodeIfPresent(String.self, forKey: .type) ?? "icon"
        self.name = try c.decodeIfPresent(String.self, forKey: .name) ?? "main"
        self.ext = try c.decodeIfPresent(String.self, forKey: .ext) ?? "png"
        self.localFileName = try c.decodeIfPresent(String.self, forKey: .localFileName) ?? ""
    }
}

struct CharacterCard: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var name: String
    var nickname: String
    var description: String
    var personality: String
    var scenario: String
    var firstMessage: String
    var alternateGreetings: [String]
    var messageExample: String
    var systemPrompt: String
    var postHistoryInstructions: String
    var creatorNotes: String
    var creator: String
    var characterVersion: String
    var tags: [String]
    /// Display-only worldview grouping label (never sent to models/director or exported to card files).
    var worldLabel: String? = nil
    var avatarFileName: String?
    var assets: [CharacterAssetReference]
    var versions: [CharacterCardVersion] = []
    var activeVersionId: UUID?
    var syncAvatarOnVersionSwitch = true
    var pinnedAvatarFileName: String?
    var embeddedLorebookId: UUID?
    var boundLorebookIds: [UUID]
    var embeddedRegexIds: [UUID]
    var depthPrompt: String
    var depthPromptDepth: Int
    /// Optional initial MVU/TavernHelper variables JSON extracted from `extensions.tavern_helper.variables` / `extensions.variables`.
    var initialVariablesJSON: String
    var defaultPresetId: UUID?
    var defaultThemeId: UUID?
    var sourceSpec: CharacterCardSpecVersion
    var sourceFormat: String
    var isFavorite: Bool
    var createdAt: Date
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        nickname: String = "",
        description: String = "",
        personality: String = "",
        scenario: String = "",
        firstMessage: String = "",
        alternateGreetings: [String] = [],
        messageExample: String = "",
        systemPrompt: String = "",
        postHistoryInstructions: String = "",
        creatorNotes: String = "",
        creator: String = "",
        characterVersion: String = "1.0",
        tags: [String] = [],
        worldLabel: String? = nil,
        avatarFileName: String? = nil,
        assets: [CharacterAssetReference] = [],
        versions: [CharacterCardVersion] = [],
        activeVersionId: UUID? = nil,
        syncAvatarOnVersionSwitch: Bool = true,
        embeddedLorebookId: UUID? = nil,
        boundLorebookIds: [UUID] = [],
        embeddedRegexIds: [UUID] = [],
        depthPrompt: String = "",
        depthPromptDepth: Int = 4,
        initialVariablesJSON: String = "",
        defaultPresetId: UUID? = nil,
        defaultThemeId: UUID? = nil,
        sourceSpec: CharacterCardSpecVersion = .v2,
        sourceFormat: String = "custom",
        isFavorite: Bool = false,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.nickname = nickname
        self.description = description
        self.personality = personality
        self.scenario = scenario
        self.firstMessage = firstMessage
        self.alternateGreetings = alternateGreetings
        self.messageExample = messageExample
        self.systemPrompt = systemPrompt
        self.postHistoryInstructions = postHistoryInstructions
        self.creatorNotes = creatorNotes
        self.creator = creator
        self.characterVersion = characterVersion
        self.tags = tags
        self.worldLabel = worldLabel
        self.avatarFileName = avatarFileName
        self.assets = assets
        self.versions = versions
        self.activeVersionId = activeVersionId
        self.syncAvatarOnVersionSwitch = syncAvatarOnVersionSwitch
        self.embeddedLorebookId = embeddedLorebookId
        self.boundLorebookIds = boundLorebookIds
        self.embeddedRegexIds = embeddedRegexIds
        self.depthPrompt = depthPrompt
        self.depthPromptDepth = depthPromptDepth
        self.initialVariablesJSON = initialVariablesJSON
        self.defaultPresetId = defaultPresetId
        self.defaultThemeId = defaultThemeId
        self.sourceSpec = sourceSpec
        self.sourceFormat = sourceFormat
        self.isFavorite = isFavorite
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.name = try c.decodeIfPresent(String.self, forKey: .name) ?? "未命名角色"
        self.nickname = try c.decodeIfPresent(String.self, forKey: .nickname) ?? ""
        self.description = try c.decodeIfPresent(String.self, forKey: .description) ?? ""
        self.personality = try c.decodeIfPresent(String.self, forKey: .personality) ?? ""
        self.scenario = try c.decodeIfPresent(String.self, forKey: .scenario) ?? ""
        self.firstMessage = try c.decodeIfPresent(String.self, forKey: .firstMessage) ?? ""
        self.alternateGreetings = try c.decodeIfPresent([String].self, forKey: .alternateGreetings) ?? []
        self.messageExample = try c.decodeIfPresent(String.self, forKey: .messageExample) ?? ""
        self.systemPrompt = try c.decodeIfPresent(String.self, forKey: .systemPrompt) ?? ""
        self.postHistoryInstructions = try c.decodeIfPresent(String.self, forKey: .postHistoryInstructions) ?? ""
        self.creatorNotes = try c.decodeIfPresent(String.self, forKey: .creatorNotes) ?? ""
        self.creator = try c.decodeIfPresent(String.self, forKey: .creator) ?? ""
        self.characterVersion = try c.decodeIfPresent(String.self, forKey: .characterVersion) ?? "1.0"
        self.tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        self.worldLabel = try c.decodeIfPresent(String.self, forKey: .worldLabel)
        self.avatarFileName = try c.decodeIfPresent(String.self, forKey: .avatarFileName)
        self.versions = try c.decodeIfPresent([CharacterCardVersion].self, forKey: .versions) ?? []
        self.activeVersionId = try c.decodeIfPresent(UUID.self, forKey: .activeVersionId)
        self.syncAvatarOnVersionSwitch = try c.decodeIfPresent(Bool.self, forKey: .syncAvatarOnVersionSwitch) ?? true
        self.pinnedAvatarFileName = try c.decodeIfPresent(String.self, forKey: .pinnedAvatarFileName)
        self.assets = try c.decodeIfPresent([CharacterAssetReference].self, forKey: .assets) ?? []
        self.embeddedLorebookId = try c.decodeIfPresent(UUID.self, forKey: .embeddedLorebookId)
        self.boundLorebookIds = try c.decodeIfPresent([UUID].self, forKey: .boundLorebookIds) ?? []
        self.embeddedRegexIds = try c.decodeIfPresent([UUID].self, forKey: .embeddedRegexIds) ?? []
        self.depthPrompt = try c.decodeIfPresent(String.self, forKey: .depthPrompt) ?? ""
        self.depthPromptDepth = try c.decodeIfPresent(Int.self, forKey: .depthPromptDepth) ?? 4
        self.initialVariablesJSON = try c.decodeIfPresent(String.self, forKey: .initialVariablesJSON) ?? ""
        self.defaultPresetId = try c.decodeIfPresent(UUID.self, forKey: .defaultPresetId)
        self.defaultThemeId = try c.decodeIfPresent(UUID.self, forKey: .defaultThemeId)
        self.sourceSpec = try c.decodeIfPresent(CharacterCardSpecVersion.self, forKey: .sourceSpec) ?? .v2
        self.sourceFormat = try c.decodeIfPresent(String.self, forKey: .sourceFormat) ?? "json"
        self.isFavorite = try c.decodeIfPresent(Bool.self, forKey: .isFavorite) ?? false
        self.createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        self.updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
    }

    var allGreetings: [String] {
        var list: [String] = []
        if !firstMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            list.append(firstMessage)
        }
        for item in alternateGreetings where !item.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            list.append(item)
        }
        return list
    }

    var displayName: String {
        nickname.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? name : nickname
    }

    var normalizedWorldLabel: String? {
        let trimmed = worldLabel?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Unified list of all Lorebooks persistently bound to this character (embedded + user-bound, deduplicated).
    var allBoundLorebookIds: [UUID] {
        var result: [UUID] = []
        if let embedded = embeddedLorebookId {
            result.append(embedded)
        }
        for lid in boundLorebookIds where !result.contains(lid) {
            result.append(lid)
        }
        return result
    }
}
