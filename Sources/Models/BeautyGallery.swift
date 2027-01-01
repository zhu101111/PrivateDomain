import Foundation

enum GallerySource: String, Codable, Sendable {
    case manual, generated, charx
}

struct GalleryCategory: Identifiable, Codable, Hashable, Sendable {
    var id = UUID()
    var name: String
    var sortOrder = 0
}

struct GalleryPhoto: Identifiable, Codable, Hashable, Sendable {
    var id = UUID()
    var fileName: String
    var title = ""
    var note = ""
    var boundCharacterIds: [UUID] = []
    var formerCharacterNames: [String] = []
    var categoryIds: [UUID] = []
    var useAsSceneArt = false
    var useAsWallpaper = false
    var isFavorite = false
    var source: GallerySource = .manual
    var hasEmbeddedCard = false
    var embeddedCardName: String?
    var needsEmbeddedScan: Bool?
    var contentHash: String?
    var pixelWidth: Int?
    var pixelHeight: Int?
    var fileSizeBytes: Int64?
    var addedAt = Date()

    var resolutionLabel: String? {
        guard let w = pixelWidth, let h = pixelHeight else { return nil }
        if max(w, h) >= 3200 { return "4K" }
        if max(w, h) >= 1920 { return "2K" }
        return nil
    }

    var details: String {
        var parts = [resolutionLabel].compactMap { $0 }
        if let w = pixelWidth, let h = pixelHeight { parts.append("\(w)×\(h)") }
        if let size = fileSizeBytes { parts.append(ByteCountFormatter.string(fromByteCount: size, countStyle: .file)) }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var aspect: CGFloat {
        guard let w = pixelWidth, let h = pixelHeight, h > 0 else { return 0.75 }
        return min(1.12, max(0.65, CGFloat(w) / CGFloat(h)))
    }

    mutating func detach(_ card: CharacterCard) {
        boundCharacterIds.removeAll { $0 == card.id }
        let matches = card.versions.filter { $0.galleryPhotoId == id || $0.avatarFileName == fileName }
        if matches.isEmpty && !formerCharacterNames.contains(card.displayName) { formerCharacterNames.append(card.displayName) }
        for slot in matches {
            let name = "\(card.displayName) · \(slot.label)"
            if !formerCharacterNames.contains(name) { formerCharacterNames.append(name) }
        }
    }
}

extension GalleryPhoto {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(UUID.self, forKey: .id), fileName: try c.decode(String.self, forKey: .fileName))
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        boundCharacterIds = try c.decodeIfPresent([UUID].self, forKey: .boundCharacterIds) ?? []
        formerCharacterNames = try c.decodeIfPresent([String].self, forKey: .formerCharacterNames) ?? []
        categoryIds = try c.decodeIfPresent([UUID].self, forKey: .categoryIds) ?? []
        useAsSceneArt = try c.decodeIfPresent(Bool.self, forKey: .useAsSceneArt) ?? false
        useAsWallpaper = try c.decodeIfPresent(Bool.self, forKey: .useAsWallpaper) ?? false
        isFavorite = try c.decodeIfPresent(Bool.self, forKey: .isFavorite) ?? false
        source = try c.decodeIfPresent(GallerySource.self, forKey: .source) ?? .manual
        hasEmbeddedCard = try c.decodeIfPresent(Bool.self, forKey: .hasEmbeddedCard) ?? false
        embeddedCardName = try c.decodeIfPresent(String.self, forKey: .embeddedCardName)
        contentHash = try c.decodeIfPresent(String.self, forKey: .contentHash)
        needsEmbeddedScan = try c.decodeIfPresent(Bool.self, forKey: .needsEmbeddedScan)
        if !c.contains(.hasEmbeddedCard) && fileName.lowercased().hasSuffix(".png") { needsEmbeddedScan = true }
        pixelWidth = try c.decodeIfPresent(Int.self, forKey: .pixelWidth)
        pixelHeight = try c.decodeIfPresent(Int.self, forKey: .pixelHeight)
        fileSizeBytes = try c.decodeIfPresent(Int64.self, forKey: .fileSizeBytes)
        addedAt = try c.decodeIfPresent(Date.self, forKey: .addedAt) ?? Date()
    }
}

enum WallpaperScope: String, Codable, Sendable {
    case currentCharacters, allSelected
}

struct WallpaperSettings: Codable, Equatable, Sendable {
    var enabled = false
    var scope: WallpaperScope = .currentCharacters
    var fallbackToAll = false
    var intervalSeconds = 120
    var shuffle = true
    var dimOpacity: Double?
    static let intervals = [60, 120, 300, 600, 0]
}

struct BeautyGallery: Codable, Equatable, Sendable {
    var items: [GalleryPhoto] = []
    var categories: [GalleryCategory] = []
    var wallpaper = WallpaperSettings()
    var migratedLegacyAssets = false

    var summary: String {
        "\(items.count) 张 · \(items.filter { $0.boundCharacterIds.isEmpty }.count) 张未绑定"
    }

    func photos(for characters: [UUID]) -> [GalleryPhoto] {
        let ids = Set(characters)
        return items.filter { !ids.isDisjoint(with: $0.boundCharacterIds) }
    }

    func sceneArt(for characters: [UUID]) -> [GalleryPhoto] {
        photos(for: characters).filter(\.useAsSceneArt)
    }

    func wallpapers(for characters: [UUID]) -> [GalleryPhoto] {
        guard wallpaper.enabled else { return [] }
        let selected = items.filter(\.useAsWallpaper)
        guard wallpaper.scope == .currentCharacters else { return selected }
        let ids = Set(characters)
        let matches = selected.filter { !ids.isDisjoint(with: $0.boundCharacterIds) }
        return matches.isEmpty && wallpaper.fallbackToAll ? selected : matches
    }

    mutating func edit(_ ids: Set<UUID>, _ change: (inout GalleryPhoto) -> Void) {
        for i in items.indices where ids.contains(items[i].id) { change(&items[i]) }
    }

    mutating func removeCategory(_ id: UUID) {
        categories.removeAll { $0.id == id }
        for i in items.indices { items[i].categoryIds.removeAll { $0 == id } }
    }

    mutating func detach(_ card: CharacterCard) {
        for i in items.indices where items[i].boundCharacterIds.contains(card.id) { items[i].detach(card) }
    }

    // Old images remain in their card packages. Never re-bind them on the next launch.
    mutating func migrate(_ cards: [CharacterCard], deleted: [CharacterCard]) {
        guard !migratedLegacyAssets else { return }
        migratedLegacyAssets = true
        for card in cards { register(card.assets, for: card, deleted: false, legacy: true) }
        for card in deleted { register(card.assets, for: card, deleted: true, legacy: true) }
    }

    mutating func register(_ assets: [CharacterAssetReference], for card: CharacterCard, deleted: Bool, legacy: Bool = false) {
        guard !assets.isEmpty else { return }
        var indices: [String: Int] = [:]
        for i in items.indices { indices[items[i].fileName] = i }
        for asset in assets where asset.isGalleryImage && StorageService.isMediaName(asset.localFileName) {
            let name = asset.localFileName
            let i = indices[name] ?? items.count
            if i == items.count {
                items.append(GalleryPhoto(fileName: name, title: asset.name, source: .charx))
                indices[name] = i
            }
            if legacy && asset.name == "剧情插图" {
                items[i].source = .generated
                items[i].useAsSceneArt = true
            }
            if deleted {
                items[i].detach(card)
            } else if !items[i].boundCharacterIds.contains(card.id) {
                items[i].boundCharacterIds.append(card.id)
            }
        }
    }
}

extension CharacterAssetReference {
    var isVideo: Bool {
        ["mov", "m4v", "mp4"].contains(ext.lowercased()) ||
            ["mov", "m4v", "mp4"].contains((localFileName as NSString).pathExtension.lowercased())
    }
    var isGalleryImage: Bool {
        let formats = ["jpg", "jpeg", "png", "gif", "webp", "heic", "heif", "avif", "bmp", "tiff", "tif"]
        return !isVideo && (formats.contains(ext.lowercased()) ||
            formats.contains((localFileName as NSString).pathExtension.lowercased()))
    }
}

extension TavernWorkspaceData {
    // Restore chat data without making local-only photos orphaned by a partial backup.
    mutating func preserveLocalPhotos(from previous: TavernWorkspaceData) {
        var local = previous.gallery
        let live = Set(characters.map(\.id))
        for card in previous.characters + previous.deletedCharacters where !live.contains(card.id) {
            local.detach(card)
        }
        if gallery.items.isEmpty && gallery.categories.isEmpty { gallery.wallpaper = local.wallpaper }
        var tagIDs = Set(gallery.categories.map(\.id))
        for tag in local.categories where tagIDs.insert(tag.id).inserted { gallery.categories.append(tag) }
        var ids = Set(gallery.items.map(\.id))
        var names = Set(gallery.items.map(\.fileName))
        let incomingHashes = Set(gallery.items.compactMap(\.contentHash))
        for var photo in local.items where names.insert(photo.fileName).inserted {
            if let hash = photo.contentHash, incomingHashes.contains(hash) { continue }
            if !ids.insert(photo.id).inserted { photo.id = UUID() }
            gallery.items.append(photo)
        }
    }

    mutating func migrateGallery() {
        gallery.migrate(characters, deleted: deletedCharacters)
    }
}
