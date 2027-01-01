import Foundation

struct CharacterCardVersion: Identifiable, Codable, Hashable, Sendable {
    var id = UUID()
    var label: String
    var galleryPhotoId: UUID?
    var avatarFileName: String?
    var snapshot: CharacterCard
    var createdAt = Date()

    init(id: UUID = UUID(), label: String, galleryPhotoId: UUID? = nil,
         avatarFileName: String? = nil, snapshot: CharacterCard, createdAt: Date = Date()) {
        self.id = id
        self.label = label
        self.galleryPhotoId = galleryPhotoId
        self.avatarFileName = avatarFileName
        self.snapshot = snapshot.baseSnapshot
        self.createdAt = createdAt
    }
}

extension CharacterCard {
    // The root UUID is also the stable lock for the original version. A missing
    // lock on pre-version sessions must never mean "follow the global selection".
    var activeSlotID: UUID {
        versions.first { $0.id == activeVersionId }?.id ?? id
    }
    var versionMedia: Set<String> {
        var names = Set([pinnedAvatarFileName].compactMap { $0 })
        if sourceFormat.hasPrefix("png("), let file = avatarFileName { names.insert(file) }
        for slot in versions {
            if let file = slot.avatarFileName { names.insert(file) }
            if let file = slot.snapshot.avatarFileName { names.insert(file) }
            names.formUnion(slot.snapshot.assets.map(\.localFileName))
        }
        return names
    }
    var slotCount: Int { versions.count + 1 }
    var activeLabel: String { label(for: activeSlotID) }
    var allVersions: [CharacterCard] { [baseSnapshot] + versions.map(\.snapshot) }

    func label(for slot: UUID) -> String {
        versions.first { $0.id == slot }?.label ?? "主卡"
    }

    func hasSlot(_ slot: UUID) -> Bool { slot == id || versions.contains { $0.id == slot } }

    var baseSnapshot: CharacterCard {
        var value = self
        value.versions = []
        value.activeVersionId = nil
        value.pinnedAvatarFileName = nil
        value.syncAvatarOnVersionSwitch = true
        return value
    }

    func resolvedCard(for versionId: UUID? = nil) -> CharacterCard {
        let desired = versionId ?? activeSlotID
        let target = hasSlot(desired) ? desired : activeSlotID
        let slot = versions.first { $0.id == target }
        var result = slot?.snapshot.baseSnapshot ?? baseSnapshot
        result.id = id
        result.isFavorite = isFavorite
        result.worldLabel = worldLabel
        if !nickname.isEmpty { result.nickname = nickname }
        result.avatarFileName = syncAvatarOnVersionSwitch
            ? slot?.avatarFileName ?? result.avatarFileName ?? avatarFileName
            : pinnedAvatarFileName ?? avatarFileName
        if slot != nil {
            result.assets += assets.filter(\.isVideo)
            result.defaultPresetId = result.defaultPresetId ?? defaultPresetId
            result.defaultThemeId = result.defaultThemeId ?? defaultThemeId
        }
        return result
    }

    func versionID(for photo: GalleryPhoto) -> UUID? {
        if let slot = slot(for: photo) { return slot.id }
        if photo.hasEmbeddedCard && avatarFileName == photo.fileName { return id }
        return nil
    }

    func slot(for photo: GalleryPhoto) -> CharacterCardVersion? {
        versions.first { $0.galleryPhotoId == photo.id || $0.avatarFileName == photo.fileName }
    }

    mutating func updateActiveData(_ edit: (inout CharacterCard) -> Void) {
        if let i = versions.firstIndex(where: { $0.id == activeVersionId }) {
            edit(&versions[i].snapshot)
        } else { edit(&self) }
        updatedAt = Date()
    }
}

extension ChatSession {
    func lockedSlot(for root: CharacterCard) -> UUID {
        let stored = lockedVersionIds?[root.id.uuidString] ?? root.id
        return root.hasSlot(stored) ? stored : root.activeSlotID
    }

    mutating func lock(_ card: CharacterCard, to slot: UUID? = nil) {
        if lockedVersionIds == nil { lockedVersionIds = [:] }
        lockedVersionIds?[card.id.uuidString] = slot ?? card.activeSlotID
    }
}

extension TavernWorkspaceData {
    // Repair locks once, including those in the trash, so a later global change
    // cannot move a session a second time.
    mutating func repairVersionLocks() -> Bool {
        var repaired = false
        var roots = [UUID: CharacterCard]()
        for i in characters.indices {
            if let slot = characters[i].activeVersionId, !characters[i].hasSlot(slot) {
                characters[i].activeVersionId = nil
                repaired = true
            }
            roots[characters[i].id] = characters[i]
        }
        func repair(_ rooms: inout [ChatSession]) {
            for i in rooms.indices {
                for id in rooms[i].characterIds {
                    guard let card = roots[id], let key = rooms[i].lockedVersionIds?[id.uuidString],
                          !card.hasSlot(key) else { continue }
                    rooms[i].lock(card)
                    repaired = true
                }
            }
        }
        repair(&sessions)
        repair(&deletedSessions)
        return repaired
    }
}
