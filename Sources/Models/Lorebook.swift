import Foundation

enum LorebookPosition: String, Codable, CaseIterable, Sendable {
    case beforeChar = "before_char"
    case afterChar = "after_char"
    case atDepth = "at_depth"

    var displayTitle: String {
        switch self {
        case .beforeChar: return "角色定义前"
        case .afterChar: return "角色定义后"
        case .atDepth: return "按深度插入对话"
        }
    }
}

struct LorebookEntry: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var comment: String
    var keys: [String]
    var secondaryKeys: [String]
    var content: String
    var isEnabled: Bool
    var isConstant: Bool
    var isSelective: Bool
    var caseSensitive: Bool
    var useRegex: Bool
    var insertionOrder: Int
    var position: LorebookPosition
    var depth: Int
    var priority: Int
    var probability: Int

    init(
        id: UUID = UUID(),
        comment: String = "",
        keys: [String] = [],
        secondaryKeys: [String] = [],
        content: String = "",
        isEnabled: Bool = true,
        isConstant: Bool = false,
        isSelective: Bool = false,
        caseSensitive: Bool = false,
        useRegex: Bool = false,
        insertionOrder: Int = 100,
        position: LorebookPosition = .beforeChar,
        depth: Int = 4,
        priority: Int = 10,
        probability: Int = 100
    ) {
        self.id = id
        self.comment = comment
        self.keys = keys
        self.secondaryKeys = secondaryKeys
        self.content = content
        self.isEnabled = isEnabled
        self.isConstant = isConstant
        self.isSelective = isSelective
        self.caseSensitive = caseSensitive
        self.useRegex = useRegex
        self.insertionOrder = insertionOrder
        self.position = position
        self.depth = depth
        self.priority = priority
        self.probability = probability
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.comment = try c.decodeIfPresent(String.self, forKey: .comment) ?? ""
        self.keys = try c.decodeIfPresent([String].self, forKey: .keys) ?? []
        self.secondaryKeys = try c.decodeIfPresent([String].self, forKey: .secondaryKeys) ?? []
        self.content = try c.decodeIfPresent(String.self, forKey: .content) ?? ""
        self.isEnabled = try c.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        self.isConstant = try c.decodeIfPresent(Bool.self, forKey: .isConstant) ?? false
        self.isSelective = try c.decodeIfPresent(Bool.self, forKey: .isSelective) ?? false
        self.caseSensitive = try c.decodeIfPresent(Bool.self, forKey: .caseSensitive) ?? false
        self.useRegex = try c.decodeIfPresent(Bool.self, forKey: .useRegex) ?? false
        self.insertionOrder = try c.decodeIfPresent(Int.self, forKey: .insertionOrder) ?? 100
        self.position = try c.decodeIfPresent(LorebookPosition.self, forKey: .position) ?? .beforeChar
        self.depth = try c.decodeIfPresent(Int.self, forKey: .depth) ?? 4
        self.priority = try c.decodeIfPresent(Int.self, forKey: .priority) ?? 10
        self.probability = try c.decodeIfPresent(Int.self, forKey: .probability) ?? 100
    }

    var displayTitle: String {
        if !comment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return comment
        }
        if let firstKey = keys.first, !firstKey.isEmpty {
            return firstKey
        }
        return "未命名条目"
    }
}

struct Lorebook: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var name: String
    var description: String
    var scanDepth: Int
    var tokenBudget: Int
    var recursiveScanning: Bool
    var isGlobalActive: Bool
    /// Display-only worldview grouping label (never alters prompt injection).
    var worldLabel: String? = nil
    var entries: [LorebookEntry]
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        description: String = "",
        scanDepth: Int = 6,
        tokenBudget: Int = 1500,
        recursiveScanning: Bool = true,
        isGlobalActive: Bool = false,
        worldLabel: String? = nil,
        entries: [LorebookEntry] = [],
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.scanDepth = scanDepth
        self.tokenBudget = tokenBudget
        self.recursiveScanning = recursiveScanning
        self.isGlobalActive = isGlobalActive
        self.worldLabel = worldLabel
        self.entries = entries
        self.updatedAt = updatedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.name = try c.decodeIfPresent(String.self, forKey: .name) ?? "未命名世界书"
        self.description = try c.decodeIfPresent(String.self, forKey: .description) ?? ""
        self.scanDepth = try c.decodeIfPresent(Int.self, forKey: .scanDepth) ?? 6
        self.tokenBudget = try c.decodeIfPresent(Int.self, forKey: .tokenBudget) ?? 1500
        self.recursiveScanning = try c.decodeIfPresent(Bool.self, forKey: .recursiveScanning) ?? true
        self.isGlobalActive = try c.decodeIfPresent(Bool.self, forKey: .isGlobalActive) ?? false
        self.worldLabel = try c.decodeIfPresent(String.self, forKey: .worldLabel)
        self.entries = try c.decodeIfPresent([LorebookEntry].self, forKey: .entries) ?? []
        self.updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
    }

    var normalizedWorldLabel: String? {
        let trimmed = worldLabel?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }
}
