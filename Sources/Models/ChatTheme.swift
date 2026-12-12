import Foundation

enum AvatarShapeStyle: String, Codable, CaseIterable, Sendable {
    case circle = "circle"
    case rounded = "rounded"
    case hidden = "hidden"

    var displayTitle: String {
        switch self {
        case .circle: return "圆形"
        case .rounded: return "圆角矩形"
        case .hidden: return "隐藏头像"
        }
    }
}

struct ChatTheme: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var name: String
    var backgroundHex: String
    var backgroundSecondaryHex: String
    var backgroundImageFileName: String?
    var backgroundDimOpacity: Double
    var userBubbleHex: String
    var userTextHex: String
    var assistantBubbleHex: String
    var assistantTextHex: String
    var accentHex: String
    var bubbleOpacity: Double
    var bubbleCornerRadius: Double
    var fontSize: Double
    var lineSpacing: Double
    var avatarShape: AvatarShapeStyle
    var customCSS: String
    var isBuiltIn: Bool

    init(
        id: UUID = UUID(),
        name: String,
        backgroundHex: String = "#11101C",
        backgroundSecondaryHex: String = "#1C1830",
        backgroundImageFileName: String? = nil,
        backgroundDimOpacity: Double = 0.45,
        userBubbleHex: String = "#6C5CE7",
        userTextHex: String = "#FFFFFF",
        assistantBubbleHex: String = "#232036",
        assistantTextHex: String = "#F2EFFA",
        accentHex: String = "#E8B968",
        bubbleOpacity: Double = 0.92,
        bubbleCornerRadius: Double = 18,
        fontSize: Double = 15.5,
        lineSpacing: Double = 4.5,
        avatarShape: AvatarShapeStyle = .circle,
        customCSS: String = "",
        isBuiltIn: Bool = false
    ) {
        self.id = id
        self.name = name
        self.backgroundHex = backgroundHex
        self.backgroundSecondaryHex = backgroundSecondaryHex
        self.backgroundImageFileName = backgroundImageFileName
        self.backgroundDimOpacity = backgroundDimOpacity
        self.userBubbleHex = userBubbleHex
        self.userTextHex = userTextHex
        self.assistantBubbleHex = assistantBubbleHex
        self.assistantTextHex = assistantTextHex
        self.accentHex = accentHex
        self.bubbleOpacity = bubbleOpacity
        self.bubbleCornerRadius = bubbleCornerRadius
        self.fontSize = fontSize
        self.lineSpacing = lineSpacing
        self.avatarShape = avatarShape
        self.customCSS = customCSS
        self.isBuiltIn = isBuiltIn
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.name = try c.decodeIfPresent(String.self, forKey: .name) ?? "自定义主题"
        self.backgroundHex = try c.decodeIfPresent(String.self, forKey: .backgroundHex) ?? "#11101C"
        self.backgroundSecondaryHex = try c.decodeIfPresent(String.self, forKey: .backgroundSecondaryHex) ?? "#1C1830"
        self.backgroundImageFileName = try c.decodeIfPresent(String.self, forKey: .backgroundImageFileName)
        self.backgroundDimOpacity = try c.decodeIfPresent(Double.self, forKey: .backgroundDimOpacity) ?? 0.45
        self.userBubbleHex = try c.decodeIfPresent(String.self, forKey: .userBubbleHex) ?? "#6C5CE7"
        self.userTextHex = try c.decodeIfPresent(String.self, forKey: .userTextHex) ?? "#FFFFFF"
        self.assistantBubbleHex = try c.decodeIfPresent(String.self, forKey: .assistantBubbleHex) ?? "#232036"
        self.assistantTextHex = try c.decodeIfPresent(String.self, forKey: .assistantTextHex) ?? "#F2EFFA"
        self.accentHex = try c.decodeIfPresent(String.self, forKey: .accentHex) ?? "#E8B968"
        self.bubbleOpacity = try c.decodeIfPresent(Double.self, forKey: .bubbleOpacity) ?? 0.92
        self.bubbleCornerRadius = try c.decodeIfPresent(Double.self, forKey: .bubbleCornerRadius) ?? 18
        self.fontSize = try c.decodeIfPresent(Double.self, forKey: .fontSize) ?? 15.5
        self.lineSpacing = try c.decodeIfPresent(Double.self, forKey: .lineSpacing) ?? 4.5
        self.avatarShape = try c.decodeIfPresent(AvatarShapeStyle.self, forKey: .avatarShape) ?? .circle
        self.customCSS = try c.decodeIfPresent(String.self, forKey: .customCSS) ?? ""
        self.isBuiltIn = try c.decodeIfPresent(Bool.self, forKey: .isBuiltIn) ?? false
    }
}

struct TavernWorkspaceData: Codable, Sendable {
    var schemaVersion: Int
    var characters: [CharacterCard]
    var sessions: [ChatSession]
    var lorebooks: [Lorebook]
    var presets: [ChatPreset]
    var regexScripts: [RegexScript]
    var personas: [UserPersona]
    var apiConnections: [APIConnection]
    var apiRoutes: [APIRoute]
    var themes: [ChatTheme]
    var quickPhrases: [QuickPhrase]
    var deletedSessions: [ChatSession]
    var deletedCharacters: [CharacterCard]
    var importedFolderFingerprints: [String]
    var globalVariables: [String: String]
    var activeSessionId: UUID?
    var activePresetId: UUID?
    var activeConnectionId: UUID?
    var activeRouteId: UUID?
    var activePersonaId: UUID?
    var activeThemeId: UUID?
    var autoCollapseThinking: Bool
    var showTokenCounter: Bool

    init(
        schemaVersion: Int = 2,
        characters: [CharacterCard] = [],
        sessions: [ChatSession] = [],
        lorebooks: [Lorebook] = [],
        presets: [ChatPreset] = [],
        regexScripts: [RegexScript] = [],
        personas: [UserPersona] = [],
        apiConnections: [APIConnection] = [],
        apiRoutes: [APIRoute] = [],
        themes: [ChatTheme] = [],
        quickPhrases: [QuickPhrase] = [],
        deletedSessions: [ChatSession] = [],
        deletedCharacters: [CharacterCard] = [],
        importedFolderFingerprints: [String] = [],
        globalVariables: [String: String] = [:],
        activeSessionId: UUID? = nil,
        activePresetId: UUID? = nil,
        activeConnectionId: UUID? = nil,
        activeRouteId: UUID? = nil,
        activePersonaId: UUID? = nil,
        activeThemeId: UUID? = nil,
        autoCollapseThinking: Bool = true,
        showTokenCounter: Bool = true
    ) {
        self.schemaVersion = schemaVersion
        self.characters = characters
        self.sessions = sessions
        self.lorebooks = lorebooks
        self.presets = presets
        self.regexScripts = regexScripts
        self.personas = personas
        self.apiConnections = apiConnections
        self.apiRoutes = apiRoutes
        self.themes = themes
        self.quickPhrases = quickPhrases
        self.deletedSessions = deletedSessions
        self.deletedCharacters = deletedCharacters
        self.importedFolderFingerprints = importedFolderFingerprints
        self.globalVariables = globalVariables
        self.activeSessionId = activeSessionId
        self.activePresetId = activePresetId
        self.activeConnectionId = activeConnectionId
        self.activeRouteId = activeRouteId
        self.activePersonaId = activePersonaId
        self.activeThemeId = activeThemeId
        self.autoCollapseThinking = autoCollapseThinking
        self.showTokenCounter = showTokenCounter
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        self.characters = try c.decodeIfPresent([CharacterCard].self, forKey: .characters) ?? []
        self.sessions = try c.decodeIfPresent([ChatSession].self, forKey: .sessions) ?? []
        self.lorebooks = try c.decodeIfPresent([Lorebook].self, forKey: .lorebooks) ?? []
        self.presets = try c.decodeIfPresent([ChatPreset].self, forKey: .presets) ?? []
        self.regexScripts = try c.decodeIfPresent([RegexScript].self, forKey: .regexScripts) ?? []
        self.personas = try c.decodeIfPresent([UserPersona].self, forKey: .personas) ?? []
        self.apiConnections = try c.decodeIfPresent([APIConnection].self, forKey: .apiConnections) ?? []
        self.apiRoutes = try c.decodeIfPresent([APIRoute].self, forKey: .apiRoutes) ?? []
        self.themes = try c.decodeIfPresent([ChatTheme].self, forKey: .themes) ?? []
        self.quickPhrases = try c.decodeIfPresent([QuickPhrase].self, forKey: .quickPhrases) ?? []
        self.deletedSessions = try c.decodeIfPresent([ChatSession].self, forKey: .deletedSessions) ?? []
        self.deletedCharacters = try c.decodeIfPresent([CharacterCard].self, forKey: .deletedCharacters) ?? []
        self.importedFolderFingerprints = try c.decodeIfPresent([String].self, forKey: .importedFolderFingerprints) ?? []
        self.globalVariables = try c.decodeIfPresent([String: String].self, forKey: .globalVariables) ?? [:]
        self.activeSessionId = try c.decodeIfPresent(UUID.self, forKey: .activeSessionId)
        self.activePresetId = try c.decodeIfPresent(UUID.self, forKey: .activePresetId)
        self.activeConnectionId = try c.decodeIfPresent(UUID.self, forKey: .activeConnectionId)
        self.activeRouteId = try c.decodeIfPresent(UUID.self, forKey: .activeRouteId)
        self.activePersonaId = try c.decodeIfPresent(UUID.self, forKey: .activePersonaId)
        self.activeThemeId = try c.decodeIfPresent(UUID.self, forKey: .activeThemeId)
        self.autoCollapseThinking = try c.decodeIfPresent(Bool.self, forKey: .autoCollapseThinking) ?? true
        self.showTokenCounter = try c.decodeIfPresent(Bool.self, forKey: .showTokenCounter) ?? true
    }
}

struct TavernBackupBundle: Codable, Sendable {
    var format: String
    var appVersion: String
    var exportedAt: Date
    var includesAPIKeys: Bool
    var workspace: TavernWorkspaceData
    var embeddedMediaBase64: [String: String]

    init(
        format: String = "privatedomain_backup_v1",
        appVersion: String = "1.1.0",
        exportedAt: Date = Date(),
        includesAPIKeys: Bool = true,
        workspace: TavernWorkspaceData,
        embeddedMediaBase64: [String: String] = [:]
    ) {
        self.format = format
        self.appVersion = appVersion
        self.exportedAt = exportedAt
        self.includesAPIKeys = includesAPIKeys
        self.workspace = workspace
        self.embeddedMediaBase64 = embeddedMediaBase64
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.format = try c.decodeIfPresent(String.self, forKey: .format) ?? "privatedomain_backup_v1"
        self.appVersion = try c.decodeIfPresent(String.self, forKey: .appVersion) ?? "1.1.0"
        self.exportedAt = try c.decodeIfPresent(Date.self, forKey: .exportedAt) ?? Date()
        self.includesAPIKeys = try c.decodeIfPresent(Bool.self, forKey: .includesAPIKeys) ?? false
        self.workspace = try c.decode(TavernWorkspaceData.self, forKey: .workspace)
        self.embeddedMediaBase64 = try c.decodeIfPresent([String: String].self, forKey: .embeddedMediaBase64) ?? [:]
    }
}
