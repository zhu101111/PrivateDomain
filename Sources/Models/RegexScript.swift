import Foundation

enum RegexPlacement: Int, Codable, CaseIterable, Hashable, Sendable {
    case userInput = 1
    case aiOutput = 2
    case slashCommand = 3
    case worldInfo = 5
    case reasoning = 6

    var displayTitle: String {
        switch self {
        case .userInput: return "用户输入"
        case .aiOutput: return "AI 输出"
        case .slashCommand: return "斜杠命令"
        case .worldInfo: return "世界书"
        case .reasoning: return "思考内容"
        }
    }
}

struct RegexScript: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var scriptName: String
    var findRegex: String
    var replaceString: String
    var trimStrings: [String]
    var placement: [RegexPlacement]
    var disabled: Bool
    var markdownOnly: Bool
    var promptOnly: Bool
    var runOnEdit: Bool
    var minDepth: Int?
    var maxDepth: Int?
    /// Non-nil means this regex is scoped exclusively to one character (never bleeds into other characters in group chat).
    var ownerCharacterId: UUID?
    /// Logical collection / group name (Tavo-style Regex Group) so users can organize and add entries under one master group.
    var groupName: String

    init(
        id: UUID = UUID(),
        scriptName: String,
        findRegex: String,
        replaceString: String = "",
        trimStrings: [String] = [],
        placement: [RegexPlacement] = [.aiOutput],
        disabled: Bool = false,
        markdownOnly: Bool = false,
        promptOnly: Bool = false,
        runOnEdit: Bool = true,
        minDepth: Int? = nil,
        maxDepth: Int? = nil,
        ownerCharacterId: UUID? = nil,
        groupName: String = ""
    ) {
        self.id = id
        self.scriptName = scriptName
        self.findRegex = findRegex
        self.replaceString = replaceString
        self.trimStrings = trimStrings
        self.placement = placement
        self.disabled = disabled
        self.markdownOnly = markdownOnly
        self.promptOnly = promptOnly
        self.runOnEdit = runOnEdit
        self.minDepth = minDepth
        self.maxDepth = maxDepth
        self.ownerCharacterId = ownerCharacterId
        self.groupName = groupName
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.scriptName = try c.decodeIfPresent(String.self, forKey: .scriptName) ?? "未命名正则"
        self.findRegex = try c.decodeIfPresent(String.self, forKey: .findRegex) ?? ""
        self.replaceString = try c.decodeIfPresent(String.self, forKey: .replaceString) ?? ""
        self.trimStrings = try c.decodeIfPresent([String].self, forKey: .trimStrings) ?? []
        self.placement = try c.decodeIfPresent([RegexPlacement].self, forKey: .placement) ?? [.aiOutput]
        self.disabled = try c.decodeIfPresent(Bool.self, forKey: .disabled) ?? false
        self.markdownOnly = try c.decodeIfPresent(Bool.self, forKey: .markdownOnly) ?? false
        self.promptOnly = try c.decodeIfPresent(Bool.self, forKey: .promptOnly) ?? false
        self.runOnEdit = try c.decodeIfPresent(Bool.self, forKey: .runOnEdit) ?? true
        self.minDepth = try c.decodeIfPresent(Int.self, forKey: .minDepth)
        self.maxDepth = try c.decodeIfPresent(Int.self, forKey: .maxDepth)
        self.ownerCharacterId = try c.decodeIfPresent(UUID.self, forKey: .ownerCharacterId)
        self.groupName = try c.decodeIfPresent(String.self, forKey: .groupName) ?? ""
    }
}
