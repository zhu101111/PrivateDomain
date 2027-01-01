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
    /// Only adapt the displayed copy. Keep the imported palette intact for editing and export.
    func readingPalette(soften: Bool) -> ChatTheme {
        guard soften else { return self }
        func brightness(_ hex: String) -> Int? {
            let raw = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
            guard raw.count == 6 || raw.count == 8,
                  let rgb = Int(raw.prefix(6), radix: 16) else { return nil }
            let red = rgb >> 16
            let green = (rgb >> 8) & 255
            let blue = rgb & 255
            return (red * 299 + green * 587 + blue * 114) / 1000
        }
        guard let base = brightness(backgroundHex), base < 110 else { return self }
        var copy = self
        if (brightness(assistantBubbleHex) ?? 0) >= 210 {
            copy.assistantBubbleHex = "#293239"
            copy.assistantTextHex = "#D8DFE2"
        }
        if (brightness(userBubbleHex) ?? 0) >= 210 {
            copy.userBubbleHex = "#294541"
            copy.userTextHex = "#D6E9E4"
        }
        return copy
    }

    var backgroundHex: String
    var backgroundSecondaryHex: String
    var backgroundImageFileName: String?
    var backgroundDimOpacity: Double
    var userBubbleHex: String
    var userTextHex: String
    var assistantBubbleHex: String
    var assistantTextHex: String
    var accentHex: String
    var mix: ChatMix? = nil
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
        self.mix = try c.decodeIfPresent(ChatMix.self, forKey: .mix)
        self.bubbleOpacity = try c.decodeIfPresent(Double.self, forKey: .bubbleOpacity) ?? 0.92
        self.bubbleCornerRadius = try c.decodeIfPresent(Double.self, forKey: .bubbleCornerRadius) ?? 18
        self.fontSize = try c.decodeIfPresent(Double.self, forKey: .fontSize) ?? 15.5
        self.lineSpacing = try c.decodeIfPresent(Double.self, forKey: .lineSpacing) ?? 4.5
        self.avatarShape = try c.decodeIfPresent(AvatarShapeStyle.self, forKey: .avatarShape) ?? .circle
        self.customCSS = try c.decodeIfPresent(String.self, forKey: .customCSS) ?? ""
        self.isBuiltIn = try c.decodeIfPresent(Bool.self, forKey: .isBuiltIn) ?? false
        if let mix = self.mix, mix != mix.normalized || mix.bubbles == .blue {
            var fixed = mix.normalized.theme
            fixed.id = id
            fixed.name = name
            fixed.isBuiltIn = isBuiltIn
            self = fixed
        }
    }
}

/// Persistent global defaults automatically inherited by every newly created single or group chat session.
struct SessionDefaultsConfig: Codable, Hashable, Sendable {
    var directorConnectionId: UUID?
    var speakingMode: GroupSpeakingMode
    var narrativePOV: NarrativePOV
    var maxAutoTurns: Int
    var longMemoryEnabled: Bool
    var firstSummaryTurn: Int?
    var autoSummaryInterval: Int
    var memorySummaryModelSource: MemorySummaryModelSource
    var memorySummaryConnectionId: UUID?
    var memorySummaryPrompt: String
    var enableRichHTMLRendering: Bool
    var htmlRendererConnectionId: UUID?
    var htmlRendererPrompt: String
    var htmlTriggersStoryContinue: Bool
    var htmlAutoPreFilterEnabled: Bool
    var stripHTMLFromStoryContext: Bool
    var targetMinWordCountOverride: Int?
    var maxAutoContinueRoundsOverride: Int?
    private var followsPreset: Bool = false
    var maxContextTokensOverride: Int? {
        didSet { followsPreset = maxContextTokensOverride == nil }
    }

    init(
        directorConnectionId: UUID? = nil,
        speakingMode: GroupSpeakingMode = .directorAuto,
        narrativePOV: NarrativePOV = .firstPerson,
        maxAutoTurns: Int = 3,
        longMemoryEnabled: Bool = true,
        firstSummaryTurn: Int? = nil,
        autoSummaryInterval: Int = 10,
        memorySummaryModelSource: MemorySummaryModelSource = .storyModel,
        memorySummaryConnectionId: UUID? = nil,
        memorySummaryPrompt: String = ChatSession.defaultMemorySummaryPrompt,
        enableRichHTMLRendering: Bool = true,
        htmlRendererConnectionId: UUID? = nil,
        htmlRendererPrompt: String = ChatSession.defaultHTMLRendererPrompt,
        htmlTriggersStoryContinue: Bool = false,
        htmlAutoPreFilterEnabled: Bool = true,
        stripHTMLFromStoryContext: Bool = true,
        targetMinWordCountOverride: Int? = nil,
        maxAutoContinueRoundsOverride: Int? = nil,
        maxContextTokensOverride: Int? = ChatPreset.defaultContextTokens
    ) {
        self.directorConnectionId = directorConnectionId
        self.speakingMode = speakingMode
        self.narrativePOV = narrativePOV
        self.maxAutoTurns = max(1, min(10, maxAutoTurns))
        self.longMemoryEnabled = longMemoryEnabled
        self.firstSummaryTurn = firstSummaryTurn
        self.autoSummaryInterval = autoSummaryInterval
        self.memorySummaryModelSource = memorySummaryModelSource
        self.memorySummaryConnectionId = memorySummaryConnectionId
        self.memorySummaryPrompt = memorySummaryPrompt
        self.enableRichHTMLRendering = enableRichHTMLRendering
        self.htmlRendererConnectionId = htmlRendererConnectionId
        self.htmlRendererPrompt = htmlRendererPrompt
        self.htmlTriggersStoryContinue = htmlTriggersStoryContinue
        self.htmlAutoPreFilterEnabled = htmlAutoPreFilterEnabled
        self.stripHTMLFromStoryContext = stripHTMLFromStoryContext
        self.targetMinWordCountOverride = targetMinWordCountOverride
        self.maxAutoContinueRoundsOverride = maxAutoContinueRoundsOverride
        self.maxContextTokensOverride = maxContextTokensOverride
        self.followsPreset = maxContextTokensOverride == nil
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.directorConnectionId = try c.decodeIfPresent(UUID.self, forKey: .directorConnectionId)
        self.speakingMode = try c.decodeIfPresent(GroupSpeakingMode.self, forKey: .speakingMode) ?? .directorAuto
        self.narrativePOV = try c.decodeIfPresent(NarrativePOV.self, forKey: .narrativePOV) ?? .firstPerson
        self.maxAutoTurns = max(1, min(10, try c.decodeIfPresent(Int.self, forKey: .maxAutoTurns) ?? 3))
        self.longMemoryEnabled = try c.decodeIfPresent(Bool.self, forKey: .longMemoryEnabled) ?? true
        self.firstSummaryTurn = try c.decodeIfPresent(Int.self, forKey: .firstSummaryTurn)
        self.autoSummaryInterval = try c.decodeIfPresent(Int.self, forKey: .autoSummaryInterval) ?? 10
        self.memorySummaryModelSource = try c.decodeIfPresent(MemorySummaryModelSource.self, forKey: .memorySummaryModelSource) ?? .storyModel
        self.memorySummaryConnectionId = try c.decodeIfPresent(UUID.self, forKey: .memorySummaryConnectionId)
        self.memorySummaryPrompt = try c.decodeIfPresent(String.self, forKey: .memorySummaryPrompt) ?? ChatSession.defaultMemorySummaryPrompt
        self.enableRichHTMLRendering = try c.decodeIfPresent(Bool.self, forKey: .enableRichHTMLRendering) ?? true
        self.htmlRendererConnectionId = try c.decodeIfPresent(UUID.self, forKey: .htmlRendererConnectionId)
        self.htmlRendererPrompt = try c.decodeIfPresent(String.self, forKey: .htmlRendererPrompt) ?? ChatSession.defaultHTMLRendererPrompt
        self.htmlTriggersStoryContinue = try c.decodeIfPresent(Bool.self, forKey: .htmlTriggersStoryContinue) ?? false
        self.htmlAutoPreFilterEnabled = try c.decodeIfPresent(Bool.self, forKey: .htmlAutoPreFilterEnabled) ?? true
        self.stripHTMLFromStoryContext = try c.decodeIfPresent(Bool.self, forKey: .stripHTMLFromStoryContext) ?? true
        self.targetMinWordCountOverride = try c.decodeIfPresent(Int.self, forKey: .targetMinWordCountOverride)
        self.maxAutoContinueRoundsOverride = try c.decodeIfPresent(Int.self, forKey: .maxAutoContinueRoundsOverride)
        let limit = try c.decodeIfPresent(Int.self, forKey: .maxContextTokensOverride)
        let follow = try c.decodeIfPresent(Bool.self, forKey: .followsPreset) ?? false
        self.maxContextTokensOverride = limit ?? (follow ? nil : ChatPreset.defaultContextTokens)
        self.followsPreset = follow && limit == nil
    }
}

struct TavernWorkspaceData: Codable, Sendable {
    // Only the local workspace on disk carries unsent text. Exported backups omit it.
    var localDrafts: [UUID: ChatDraft]?
    var studio = StudioNotebook()
    var mediaServices = MediaServices()
    var gallery = BeautyGallery()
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
    var defaultSessionConfig: SessionDefaultsConfig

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
        showTokenCounter: Bool = true,
        defaultSessionConfig: SessionDefaultsConfig = SessionDefaultsConfig()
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
        self.defaultSessionConfig = defaultSessionConfig
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        if decoder.userInfo[StorageService.workspaceValidation] != nil {
            guard (1...2).contains(schemaVersion),
                  c.contains(.characters) || c.contains(.sessions) else { throw WorkspaceError.invalid }
            for key in [CodingKeys.characters, .sessions] where c.contains(key) {
                if try c.decodeNil(forKey: key) { throw WorkspaceError.invalid }
            }
        }
        self.localDrafts = try c.decodeIfPresent([UUID: ChatDraft].self, forKey: .localDrafts)
        self.gallery = try c.decodeIfPresent(BeautyGallery.self, forKey: .gallery) ?? BeautyGallery()
        self.studio = try c.decodeIfPresent(StudioNotebook.self, forKey: .studio) ?? StudioNotebook()
        self.mediaServices = try c.decodeIfPresent(MediaServices.self, forKey: .mediaServices) ?? MediaServices()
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
        if decoder.userInfo[StorageService.workspaceValidation] != nil {
            guard gallery.items.allSatisfy({ StorageService.isMediaName($0.fileName) }),
                  Set(gallery.items.map(\.id)).count == gallery.items.count,
                  Set(gallery.items.map(\.fileName)).count == gallery.items.count,
                  Set(gallery.categories.map(\.id)).count == gallery.categories.count,
                  WallpaperSettings.intervals.contains(gallery.wallpaper.intervalSeconds),
                  (0...1).contains(gallery.wallpaper.dimOpacity ?? 0) else { throw WorkspaceError.invalid }
            var ids = Set<UUID>()
            for room in sessions + deletedSessions {
                guard ids.insert(room.id).inserted else { throw WorkspaceError.invalid }
            }
        }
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
        self.defaultSessionConfig = try c.decodeIfPresent(SessionDefaultsConfig.self, forKey: .defaultSessionConfig) ?? SessionDefaultsConfig()
    }
}

struct TavernBackupBundle: Codable, Sendable {
    var format: String
    var appVersion: String
    var exportedAt: Date
    var includesAPIKeys: Bool
    var workspace: TavernWorkspaceData
    var embeddedMediaBase64: [String: String]
    var streamedMedia: BackupMediaIndex?
    var mediaCount: Int { embeddedMediaBase64.count + (streamedMedia?.ranges.count ?? 0) }

    private enum CodingKeys: String, CodingKey {
        case format, appVersion, exportedAt, includesAPIKeys, workspace, embeddedMediaBase64
    }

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
        if decoder.userInfo[StorageService.workspaceValidation] != nil {
            guard c.contains(.format), format == "privatedomain_backup_v1",
                  try !c.decodeNil(forKey: .format) else { throw WorkspaceError.invalid }
        }
        self.appVersion = try c.decodeIfPresent(String.self, forKey: .appVersion) ?? "1.1.0"
        self.exportedAt = try c.decodeIfPresent(Date.self, forKey: .exportedAt) ?? Date()
        self.includesAPIKeys = try c.decodeIfPresent(Bool.self, forKey: .includesAPIKeys) ?? false
        self.workspace = try c.decode(TavernWorkspaceData.self, forKey: .workspace)
        self.embeddedMediaBase64 = try c.decodeIfPresent([String: String].self, forKey: .embeddedMediaBase64) ?? [:]
    }
}
