import XCTest
@testable import PrivateDomain

final class CharacterVersionTests: XCTestCase {
    private func storage() -> StorageService {
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: temp) }
        return StorageService(customRoot: temp)
    }

    @MainActor private func setupStore() async throws -> TavernStore {
        let store = TavernStore(storage: storage())
        for _ in 0..<100 where !store.isLoaded { try await Task.sleep(nanoseconds: 30_000_000) }
        XCTAssertTrue(store.isLoaded)
        let a = Lorebook(name: "A"), b = Lorebook(name: "B")
        let ra = RegexScript(scriptName: "A", findRegex: "a")
        let rb = RegexScript(scriptName: "B", findRegex: "b")
        var root = CharacterCard(name: "晚晴", description: "base-setting", firstMessage: "原始开场")
        let other = CharacterCard(name: "舟")
        let aa = CharacterCard(name: "晚晴", description: "alpha-setting", firstMessage: "开场A",
                               boundLorebookIds: [a.id], embeddedRegexIds: [ra.id])
        let bb = CharacterCard(name: "晚晴", description: "beta-setting", firstMessage: "开场B",
                               boundLorebookIds: [b.id], embeddedRegexIds: [rb.id])
        root.versions = [CharacterCardVersion(label: "A版", snapshot: aa), CharacterCardVersion(label: "B版", snapshot: bb)]
        root.activeVersionId = root.versions[0].id
        store.workspace = TavernWorkspaceData(characters: [root, other])
        store.workspace.lorebooks = [a, b]
        store.workspace.regexScripts = [ra, rb]
        return store
    }

    @MainActor private func assertB(_ room: ChatSession, root: CharacterCard, store: TavernStore) throws {
        XCTAssertEqual(room.lockedVersionIds?[root.id.uuidString], root.versions[1].id)
        XCTAssertEqual(store.resolvedCharacter(id: root.id, in: room)?.description, "beta-setting")
        XCTAssertEqual(store.activeLorebooks(for: room, speakerCharacterId: root.id).map(\.name), ["B"])
        XCTAssertEqual(store.activeRegexScripts(for: room, speakerCharacterId: root.id).map(\.scriptName), ["B"])
        XCTAssertTrue(store.activeGlobalRegexScripts(for: room).isEmpty)
        let prompt = try XCTUnwrap(store.previewAssembledContext(for: room.id, asCharacterId: root.id))
        let body = prompt.messages.map(\.content).joined()
        XCTAssertTrue(body.contains("beta-setting"))
        XCTAssertFalse(body.contains("alpha-setting"))
        XCTAssertEqual(store.character(for: root.id)?.activeVersionId, root.versions[0].id)
    }

    @MainActor func testGroupOverrideResolvesGreetingPromptBooksAndRegexWithoutChangingGlobal() async throws {
        let store = try await setupStore()
        let cards = store.workspace.characters
        let root = cards[0]
        let room = store.createGroupSession(title: "", characters: cards, lockedVersionIds: [root.id.uuidString: root.versions[1].id])
        XCTAssertEqual(room.messages.first?.content, "开场B")
        try assertB(room, root: root, store: store)
        XCTAssertTrue(store.activeLorebooks(for: room, speakerCharacterId: cards[1].id).isEmpty)
        XCTAssertTrue(store.activeRegexScripts(for: room, speakerCharacterId: cards[1].id).isEmpty)
        let regular = store.createGroupSession(title: "", characters: cards)
        XCTAssertEqual(regular.messages.first?.content, "开场A")
    }

    @MainActor func testInviteOverrideKeepsPriorHistoryPrivateAndGlobalUnchanged() async throws {
        let store = try await setupStore()
        let cards = store.workspace.characters
        let root = cards[0]
        let third = CharacterCard(name: "林", firstMessage: "private")
        store.workspace.characters.append(third)
        let start = store.createGroupSession(title: "旧群", characters: [third, cards[1]])
        store.addCharacterToSession(sessionId: start.id, character: root, versionId: root.versions[1].id)
        let room = try XCTUnwrap(store.workspace.sessions.first)
        XCTAssertFalse(try XCTUnwrap(room.messages.first).visibleTo.contains(root.id.uuidString))
        try assertB(room, root: root, store: store)
    }

    @MainActor func testSingleLocksAndManualSwitchKeepMessagesAndOldBooksIsolated() async throws {
        let store = try await setupStore()
        let root = store.workspace.characters[0]
        let old = store.createSession(for: root)
        let b = root.versions[1].id
        store.activateVersion(b, for: root.id, syncAvatar: false)
        let fresh = store.createSession(for: root)
        XCTAssertEqual(old.messages.first?.content, "开场A")
        XCTAssertEqual(fresh.messages.first?.content, "开场B")
        XCTAssertEqual(store.resolvedCharacter(id: root.id, in: old)?.description, "alpha-setting")
        store.workspace.sessions[1].attachedLorebookIds = root.versions[0].snapshot.allBoundLorebookIds
        store.switchSessionVersion(b, characterId: root.id, sessionId: old.id)
        let changed = store.workspace.sessions[1]
        XCTAssertEqual(old.messages, changed.messages)
        XCTAssertEqual(store.activeLorebooks(for: changed).map(\.name), ["B"])
        store.activateVersion(root.versions[0].id, for: root.id, syncAvatar: true)
        try assertB(changed, root: root, store: store)
        try assertB(store.createSession(for: root, versionId: b), root: root, store: store)
    }

    func testLegacyWorkspaceAndBackupAndPreVersionRoom() throws {
        let id = UUID()
        let json = #"{"schemaVersion":2,"characters":[{"name":"甲","id":"\#(id)","description":"保留"}],"sessions":[{"characterIds":["\#(id)"]}]}"#
        let backup = #"{"format":"privatedomain_backup_v1","workspace":\#(json),"embeddedMediaBase64":{}}"#
        for old in [try StorageService.decodeWorkspaceFile(TavernWorkspaceData.self, data: Data(json.utf8)),
                    try StorageService.decodeWorkspaceFile(TavernBackupBundle.self, data: Data(backup.utf8)).workspace] {
            var card = try XCTUnwrap(old.characters.first)
            let room = try XCTUnwrap(old.sessions.first)
            XCTAssertNil(room.lockedVersionIds)
            XCTAssertTrue(card.versions.isEmpty && card.syncAvatarOnVersionSwitch)
            XCTAssertNil(card.activeVersionId)
            XCTAssertTrue(old.gallery.items.isEmpty)
            card.versions = [CharacterCardVersion(label: "B", snapshot: CharacterCard(name: "乙"))]
            card.activeVersionId = card.versions[0].id
            XCTAssertEqual(card.resolvedCard(for: room.lockedSlot(for: card)).description, "保留")
        }
    }

    @MainActor func testEmbeddedPNGBytesSharedAcrossReattachmentAndDeletion() async throws {
        let store = try await setupStore()
        let root = store.workspace.characters[0]
        let card = CharacterCard(name: "古风", description: "古风设定", firstMessage: "又见面了")
        let png = try TavernFormatParser.exportCharacterPNG(card, avatarPNGData: nil, embeddedLorebook: nil,
                                                           embeddedRegexScripts: [RegexScript(scriptName: "古风", findRegex: "z")])
        let result = try await GalleryMediaService.shared.save(png, compact: true, excluding: [], storage: store.storage)
        let photo = try XCTUnwrap(result)
        XCTAssertTrue(photo.hasEmbeddedCard)
        XCTAssertEqual(photo.embeddedCardName, "古风")
        XCTAssertFalse(photo.useAsWallpaper || photo.useAsSceneArt)
        XCTAssertTrue(store.insertGalleryPhoto(photo))
        let id = try await store.mountVersion(photoId: photo.id, characterId: root.id, label: "古风版", activate: true)
        let again = try await store.mountVersion(photoId: photo.id, characterId: root.id)
        XCTAssertEqual(id, again)
        let active = try XCTUnwrap(store.character(for: root.id))
        XCTAssertEqual(active.versions.last?.avatarFileName, photo.fileName)
        XCTAssertEqual(active.versions.last?.snapshot.avatarFileName, photo.fileName)
        XCTAssertEqual(active.resolvedCard().description, "古风设定")
        XCTAssertEqual(store.regexScripts(ownedBy: root.id).map(\.scriptName), ["古风"])
        let room = store.createSession(for: active)
        store.removeVersion(id, for: root.id)
        XCTAssertEqual(store.character(for: root.id)?.activeVersionId, root.versions.last?.id)
        XCTAssertEqual(store.workspace.sessions.first?.lockedVersionIds?[root.id.uuidString], root.versions.last?.id)
        XCTAssertEqual(room.messages.first?.content, store.workspace.sessions.first?.messages.first?.content)
        try await store.mountVersion(photoId: photo.id, characterId: root.id, label: "古风版")
        store.deleteCharacter(id: root.id)
        store.emptyTrash()
        await store.flushPendingChanges()
        let item = try XCTUnwrap(store.workspace.gallery.items.first)
        XCTAssertTrue(item.boundCharacterIds.isEmpty)
        XCTAssertEqual(item.formerCharacterNames.filter { $0 == "晚晴 · 古风版" }.count, 1)
        XCTAssertEqual(store.storage.loadMediaData(fileName: photo.fileName), png)
        XCTAssertEqual(Set(try PNGChunkCodec.extractTextChunks(from: png).keys), ["chara", "ccv3"])
    }

    @MainActor func testPNGImportDeduplicatesAndRestoresSlotWithoutDuplicatingCharacter() async throws {
        let store = try await setupStore()
        let root = store.workspace.characters[0]
        let png = try TavernFormatParser.exportCharacterPNG(CharacterCard(name: root.name, description: "other"),
            avatarPNGData: nil, embeddedLorebook: Lorebook(name: "other", entries: [
                LorebookEntry(comment: "other", keys: [], content: "unique-book", isConstant: true)
            ]))
        try store.importRawData(png, fileName: "first.png")
        try store.importRawData(png, fileName: "repeat.png")
        XCTAssertEqual(store.workspace.characters.count, 2)
        XCTAssertEqual(store.workspace.gallery.items.count, 1)
        let updated = try XCTUnwrap(store.character(for: root.id))
        XCTAssertEqual(updated.versions.count, root.versions.count + 1)
        XCTAssertEqual(updated.activeSlotID, root.activeSlotID)
        let slot = try XCTUnwrap(updated.versions.last)
        let room = store.createSession(for: root, versionId: slot.id)
        XCTAssertEqual(store.activeLorebooks(for: room).first?.entries.first?.content, "unique-book")
        store.deleteCharacter(id: root.id)
        XCTAssertTrue(store.workspace.gallery.items[0].boundCharacterIds.isEmpty)
        store.restoreDeletedCharacter(id: root.id)
        XCTAssertEqual(store.workspace.gallery.items[0].boundCharacterIds, [root.id])
        XCTAssertEqual(store.resolvedCharacter(id: root.id, in: room)?.description, "other")
    }

    func testVersionFilesSurviveGalleryRemovalBackupAndCollision() throws {
        let svc = storage()
        let data = Data(repeating: 42, count: 8 * 1024 * 1024 + 1)
        let original = try XCTUnwrap(svc.saveMedia(data))
        let avatar = try XCTUnwrap(svc.saveMedia(Data([5])))
        var root = CharacterCard(name: "甲")
        root.versions = [CharacterCardVersion(label: "别版", avatarFileName: original, snapshot: CharacterCard(name: "甲", avatarFileName: avatar))]
        root.activeVersionId = root.versions[0].id
        let ws = TavernWorkspaceData(characters: [root])
        XCTAssertEqual(svc.collectReferencedMedia(in: ws), [original, avatar])
        let url = try svc.exportBackupFile(workspace: ws, includeAPIKeys: false)
        let backup = try StorageService.readBackup(at: url)
        XCTAssertEqual(backup.mediaCount, 2)
        let other = storage()
        _ = other.saveNamedMedia(Data([7]), fileName: original)
        _ = other.saveNamedMedia(Data([8]), fileName: avatar)
        let restored = try other.installBackup(backup, preserveOriginal: false)
        let slot = try XCTUnwrap(restored.characters.first?.versions.first)
        XCTAssertNotEqual(slot.avatarFileName, original)
        XCTAssertNotEqual(slot.snapshot.avatarFileName, avatar)
        XCTAssertEqual(other.loadMediaData(fileName: try XCTUnwrap(slot.avatarFileName)), data)
        XCTAssertEqual(other.loadMediaData(fileName: try XCTUnwrap(slot.snapshot.avatarFileName)), Data([5]))
    }
}
