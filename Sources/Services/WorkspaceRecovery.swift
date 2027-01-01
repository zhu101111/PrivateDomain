import Foundation

enum WorkspaceError: LocalizedError {
    case invalid, media, busy, useRestore

    var errorDescription: String? {
        switch self {
        case .invalid: return "数据不完整或版本不兼容，请检查文件或升级应用。"
        case .media: return "备份中的媒体文件无效或无法写入，原工作区已保留。"
        case .busy: return "请等待生成或保存完成后再恢复。"
        case .useRestore: return "这是完整备份，请在「备份与专属文件夹」中确认恢复。"
        }
    }
}

extension StorageService {
    static let workspaceValidation = CodingUserInfoKey(rawValue: "validateWorkspaceFile")!

    static func decodeWorkspaceFile<T: Decodable>(_ type: T.Type, data: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.userInfo[workspaceValidation] = true
        decoder.dateDecodingStrategy = .iso8601
        do { return try decoder.decode(type, from: data) }
        catch is DecodingError {
            decoder.dateDecodingStrategy = .deferredToDate
            guard let value = try? decoder.decode(type, from: data) else { throw WorkspaceError.invalid }
            return value
        }
    }

    static func readBackup(at url: URL) throws -> TavernBackupBundle {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        if data.count > 8 * 1024 * 1024, data.starts(with: BackupMediaIndex.prefix) {
            return try BackupMediaIndex.open(data)
        }
        return try decodeWorkspaceFile(TavernBackupBundle.self, data: data)
    }

    static func isMediaName(_ name: String) -> Bool {
        !name.isEmpty && !name.hasPrefix(".") && !name.contains("/") &&
            !name.contains("\\") && !name.contains("\0")
    }

    /// Never replace existing media. If a backup reuses a name for different bytes,
    /// assign a fresh name and update only the incoming workspace.
    func installBackup(_ bundle: TavernBackupBundle, preserveOriginal: Bool, local: TavernWorkspaceData? = nil) throws -> TavernWorkspaceData {
        var restored = bundle.workspace
        restored.localDrafts = nil
        let names = collectReferencedMedia(in: restored)
        guard names.allSatisfy(Self.isMediaName) else { throw WorkspaceError.media }
        var remap = [String: String]()
        var created = [URL]()
        do {
            for name in names {
                guard let bytes = try bundle.mediaBytes(named: name) else { continue }
                guard !bytes.isEmpty else { throw WorkspaceError.media }
                var target = mediaDirectory.appendingPathComponent(name)
                if FileManager.default.fileExists(atPath: target.path) {
                    if try Data(contentsOf: target) == bytes { continue }
                    let replacement = UUID().uuidString + "." + target.pathExtension
                    remap[name] = replacement
                    target = mediaDirectory.appendingPathComponent(replacement)
                }
                try bytes.write(to: target, options: .withoutOverwriting)
                created.append(target)
            }
            if !remap.isEmpty { restored.remapMedia(remap) }
            if preserveOriginal, FileManager.default.fileExists(atPath: workspaceFileURL.path) {
                let copy = dataDirectory.appendingPathComponent("workspace-unreadable-\(UUID().uuidString).json")
                try FileManager.default.copyItem(at: workspaceFileURL, to: copy)
            }
            restored.migrateGallery()
            if let local { restored.preserveLocalPhotos(from: local) }
            try saveShardedWorkspace(
                restored,
                dirty: .all,
                dirtySessionIds: Set(restored.sessions.map(\.id)),
                dirtyDeletedSessionIds: Set(restored.deletedSessions.map(\.id)),
                removedSessionIds: [],
                removedDeletedSessionIds: []
            )
            return restored
        } catch {
            for url in created { try? FileManager.default.removeItem(at: url) }
            throw error
        }
    }
}

private extension TavernWorkspaceData {
    mutating func remapMedia(_ replacements: [String: String]) {
        func name(_ original: String) -> String { replacements[original] ?? original }
        func update(_ cards: inout [CharacterCard]) {
            for i in cards.indices {
                cards[i].pinnedAvatarFileName = cards[i].pinnedAvatarFileName.map(name)
                for j in cards[i].versions.indices {
                    var slot = cards[i].versions[j]
                    slot.avatarFileName = slot.avatarFileName.map(name)
                    slot.snapshot.avatarFileName = slot.snapshot.avatarFileName.map(name)
                    for k in slot.snapshot.assets.indices {
                        slot.snapshot.assets[k].localFileName = name(slot.snapshot.assets[k].localFileName)
                    }
                    cards[i].versions[j] = slot
                }
                cards[i].avatarFileName = cards[i].avatarFileName.map(name)
                for j in cards[i].assets.indices {
                    cards[i].assets[j].localFileName = name(cards[i].assets[j].localFileName)
                }
            }
        }
        func updateRooms(_ rooms: inout [ChatSession]) {
            for i in rooms.indices {
                for j in rooms[i].messages.indices {
                    var msg = rooms[i].messages[j]
                    msg.imageFileNames = msg.imageFileNames.map(name)
                    msg.sceneArt = msg.sceneArt.mapValues { $0.map(name) }
                    rooms[i].messages[j] = msg
                }
            }
        }
        for i in gallery.items.indices { gallery.items[i].fileName = name(gallery.items[i].fileName) }
        update(&characters)
        update(&deletedCharacters)
        updateRooms(&sessions)
        updateRooms(&deletedSessions)
        for i in themes.indices { themes[i].backgroundImageFileName = themes[i].backgroundImageFileName.map(name) }
        for i in personas.indices { personas[i].avatarFileName = personas[i].avatarFileName.map(name) }
    }
}
