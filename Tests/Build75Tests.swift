import XCTest
@testable import PrivateDomain

final class Build75Tests: XCTestCase {
    private func makeStorage() -> StorageService {
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: temp) }
        return StorageService(customRoot: temp)
    }

    func testShardedWorkspaceRoundTripIncrementalSkipAndLegacyFallback() throws {
        let svc = makeStorage()
        let book = Lorebook(name: "翁法罗斯", worldLabel: "崩坏：星穹铁道", entries: [
            LorebookEntry(comment: "设定", keys: ["缇宝"], content: "圣城引路人")
        ])
        let card = CharacterCard(name: "缇宝", worldLabel: "崩坏：星穹铁道", boundLorebookIds: [book.id])
        let script = RegexScript(scriptName: "状态栏", findRegex: "hud", ownerCharacterId: card.id)
        let s1 = ChatSession(title: "会话一", characterIds: [card.id], messages: [
            ChatMessage(role: .assistant, senderName: "缇宝", content: "早安")
        ])
        let s2 = ChatSession(title: "会话二", characterIds: [card.id], messages: [
            ChatMessage(role: .assistant, senderName: "缇宝", content: "晚安")
        ])
        var ws = TavernWorkspaceData(
            characters: [card],
            sessions: [s1, s2],
            lorebooks: [book],
            regexScripts: [script]
        )

        try svc.saveShardedWorkspace(
            ws,
            dirty: .all,
            dirtySessionIds: [s1.id, s2.id],
            dirtyDeletedSessionIds: [],
            removedSessionIds: [],
            removedDeletedSessionIds: []
        )
        XCTAssertTrue(FileManager.default.fileExists(atPath: svc.manifestFileURL.path))
        let loreURL = svc.shardsDirectoryURL.appendingPathComponent("lorebooks.json")
        let s1URL = svc.shardsDirectoryURL.appendingPathComponent("sessions/\(s1.id.uuidString).json")
        let s2URL = svc.shardsDirectoryURL.appendingPathComponent("sessions/\(s2.id.uuidString).json")
        let oldLoreDate = Date(timeIntervalSince1970: 1_700_000_000)
        let oldS2Date = Date(timeIntervalSince1970: 1_700_000_100)
        try FileManager.default.setAttributes([.modificationDate: oldLoreDate], ofItemAtPath: loreURL.path)
        try FileManager.default.setAttributes([.modificationDate: oldS2Date], ofItemAtPath: s2URL.path)

        ws.sessions[0].title = "会话一（已改）"
        try svc.saveShardedWorkspace(
            ws,
            dirty: [],
            dirtySessionIds: [s1.id],
            dirtyDeletedSessionIds: [],
            removedSessionIds: [],
            removedDeletedSessionIds: []
        )
        let afterLoreDate = try FileManager.default.attributesOfItem(atPath: loreURL.path)[.modificationDate] as? Date
        let afterS2Date = try FileManager.default.attributesOfItem(atPath: s2URL.path)[.modificationDate] as? Date
        XCTAssertEqual(afterLoreDate, oldLoreDate)
        XCTAssertEqual(afterS2Date, oldS2Date)
        XCTAssertTrue(FileManager.default.fileExists(atPath: s1URL.path))

        let reloaded = try XCTUnwrap(svc.loadShardedWorkspace())
        XCTAssertEqual(reloaded.characters.first?.worldLabel, "崩坏：星穹铁道")
        XCTAssertEqual(reloaded.lorebooks.first?.worldLabel, "崩坏：星穹铁道")
        XCTAssertEqual(reloaded.sessions.first(where: { $0.id == s1.id })?.title, "会话一（已改）")
        XCTAssertEqual(reloaded.regexScripts.first?.scriptName, "状态栏")
        XCTAssertGreaterThan(svc.computeWorkspaceDiskBytes(), 0)

        // Removing manifest falls back cleanly to legacy workspace.json.
        let legacySvc = makeStorage()
        XCTAssertNil(try legacySvc.loadShardedWorkspace())
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        legacySvc.ensureDedicatedFolderStructure()
        try encoder.encode(ws).write(to: legacySvc.workspaceFileURL, options: [.atomic])
        let legacyLoaded = try XCTUnwrap(legacySvc.loadWorkspace())
        XCTAssertEqual(legacyLoaded.characters.first?.name, "缇宝")
    }

    func testBackupWithoutGalleryPreservesVersionPhotoRecords() {
        let svc = makeStorage()
        let versionPhoto = GalleryPhoto(fileName: "ver.png", title: "版本原图", hasEmbeddedCard: true)
        let loosePhoto = GalleryPhoto(fileName: "loose.jpg", title: "独立美照")
        var card = CharacterCard(name: "缇安")
        card.versions = [
            CharacterCardVersion(
                label: "8.4",
                galleryPhotoId: versionPhoto.id,
                avatarFileName: versionPhoto.fileName,
                snapshot: CharacterCard(name: "缇安", description: "ver8.4")
            )
        ]
        var ws = TavernWorkspaceData(characters: [card])
        ws.gallery = BeautyGallery(items: [versionPhoto, loosePhoto])
        let backedUp = svc.backupWorkspace(ws, includeAPIKeys: false, includeGalleryInBackup: false)
        XCTAssertEqual(backedUp.gallery.items.map(\.id), [versionPhoto.id])
        XCTAssertFalse(backedUp.gallery.items.contains(where: { $0.id == loosePhoto.id }))
    }

    @MainActor func testMergeCharacterPreservesLoreRegexSessionsAndWorldLabel() async throws {
        let store = TavernStore(storage: makeStorage())
        for _ in 0..<100 where !store.isLoaded { try await Task.sleep(nanoseconds: 20_000_000) }
        XCTAssertTrue(store.isLoaded)

        let book = Lorebook(name: "雪莉专属书")
        let script = RegexScript(scriptName: "雪莉正则", findRegex: "hud")
        let target = CharacterCard(name: "橘雪莉", description: "v2.1主卡", characterVersion: "2.1")
        let source = CharacterCard(
            name: "橘雪梨",
            description: "manosaba版",
            worldLabel: "魔法少女的魔女审判",
            boundLorebookIds: [book.id],
            embeddedRegexIds: [script.id]
        )
        var ownScript = script
        ownScript.ownerCharacterId = source.id
        let oldSession = ChatSession(title: "旧雪梨对话", characterIds: [source.id], messages: [
            ChatMessage(role: .assistant, senderName: "橘雪梨", content: "manosaba")
        ])

        store.workspace = TavernWorkspaceData(
            characters: [target, source],
            sessions: [oldSession],
            lorebooks: [book],
            regexScripts: [ownScript]
        )

        let slotId = try XCTUnwrap(store.mergeCharacter(source.id, into: target.id, label: "manosaba版"))
        XCTAssertEqual(store.workspace.characters.count, 1)
        let merged = try XCTUnwrap(store.character(for: target.id))
        XCTAssertEqual(merged.activeSlotID, target.id)
        XCTAssertEqual(merged.worldLabel, "魔法少女的魔女审判")
        XCTAssertEqual(merged.versions.count, 1)
        XCTAssertEqual(merged.versions[0].id, slotId)
        XCTAssertEqual(merged.versions[0].label, "manosaba版")
        XCTAssertEqual(merged.versions[0].snapshot.boundLorebookIds, [book.id])
        XCTAssertEqual(store.workspace.regexScripts.first?.ownerCharacterId, slotId)

        let remappedSession = try XCTUnwrap(store.workspace.sessions.first(where: { $0.id == oldSession.id }))
        XCTAssertEqual(remappedSession.characterIds, [target.id])
        XCTAssertEqual(remappedSession.lockedVersionIds?[target.id.uuidString], slotId)
        XCTAssertEqual(store.resolvedCharacter(id: target.id, in: remappedSession)?.description, "manosaba版")
    }

    @MainActor func testWorldLabelLegacyDecodeExportAndPromptIsolation() async throws {
        let legacyJSON = """
        {"id":"\(UUID().uuidString)","name":"旧角色","description":"测试","createdAt":"2026-01-01T00:00:00Z","updatedAt":"2026-01-01T00:00:00Z"}
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decodedCard = try decoder.decode(CharacterCard.self, from: Data(legacyJSON.utf8))
        XCTAssertNil(decodedCard.worldLabel)

        let legacyBookJSON = """
        {"id":"\(UUID().uuidString)","name":"旧书","updatedAt":"2026-01-01T00:00:00Z"}
        """
        let decodedBook = try decoder.decode(Lorebook.self, from: Data(legacyBookJSON.utf8))
        XCTAssertNil(decodedBook.worldLabel)

        let secretWorld = "INTERNAL_WORLD_LABEL_9988"
        let book = Lorebook(name: "测试世界书", isGlobalActive: false, worldLabel: secretWorld, entries: [
            LorebookEntry(comment: "常驻", keys: [], content: "世界设定正文", isConstant: true)
        ])
        let card = CharacterCard(name: "测试角色", description: "角色正文", worldLabel: secretWorld, boundLorebookIds: [book.id])
        let exportedCard = String(decoding: try TavernFormatParser.exportCharacterJSONData(card, embeddedLorebook: book), as: UTF8.self)
        let exportedBook = String(decoding: try TavernFormatParser.exportLorebookJSON(book), as: UTF8.self)
        XCTAssertFalse(exportedCard.contains(secretWorld))
        XCTAssertFalse(exportedCard.contains("worldLabel"))
        XCTAssertFalse(exportedBook.contains(secretWorld))
        XCTAssertFalse(exportedBook.contains("worldLabel"))

        let store = TavernStore(storage: makeStorage())
        for _ in 0..<100 where !store.isLoaded { try await Task.sleep(nanoseconds: 20_000_000) }
        store.workspace = TavernWorkspaceData(characters: [card], lorebooks: [book])
        let session = store.createSession(for: card)
        let prompt = try XCTUnwrap(store.previewAssembledContext(for: session.id, asCharacterId: card.id))
        let combined = prompt.messages.map(\.content).joined(separator: "\n")
        XCTAssertFalse(combined.contains(secretWorld))
        XCTAssertTrue(combined.contains("世界设定正文"))
    }

    @MainActor func testLorebookReverseBindingAndLookupIndexRefresh() async throws {
        let store = TavernStore(storage: makeStorage())
        for _ in 0..<100 where !store.isLoaded { try await Task.sleep(nanoseconds: 20_000_000) }

        let shared = Lorebook(name: "命运三子共用书", worldLabel: "星穹铁道")
        var tribbie = CharacterCard(name: "缇宝", worldLabel: "星穹铁道")
        let alt = CharacterCard(name: "缇宝", description: "8.4版本")
        let vSlot = CharacterCardVersion(label: "8.4", snapshot: alt)
        tribbie.versions = [vSlot]
        tribbie.activeVersionId = vSlot.id
        let trianne = CharacterCard(name: "缇安", worldLabel: "星穹铁道")
        store.workspace = TavernWorkspaceData(characters: [tribbie, trianne], lorebooks: [shared])

        store.updateLorebookBoundCharacters(lorebookId: shared.id, characterIds: [tribbie.id, trianne.id], syncAllVersions: false)
        XCTAssertEqual(Set(store.lorebookOwnerIds(for: shared.id)), [tribbie.id, trianne.id])
        XCTAssertFalse(store.character(for: tribbie.id)!.boundLorebookIds.contains(shared.id))
        XCTAssertTrue(store.character(for: tribbie.id)!.versions[0].snapshot.boundLorebookIds.contains(shared.id))

        store.updateLorebookBoundCharacters(lorebookId: shared.id, characterIds: [tribbie.id], syncAllVersions: true)
        XCTAssertEqual(store.lorebookOwnerIds(for: shared.id), [tribbie.id])
        XCTAssertTrue(store.character(for: tribbie.id)!.boundLorebookIds.contains(shared.id))
        XCTAssertEqual(store.allWorldLabels(), ["星穹铁道"])

        // Clearing the last label on both character and lorebook removes it from cached labels.
        store.setCharacterWorldLabel(nil, for: tribbie.id)
        store.setCharacterWorldLabel(nil, for: trianne.id)
        store.setLorebookWorldLabel(nil, for: shared.id)
        XCTAssertTrue(store.allWorldLabels().isEmpty)
    }

    func testChoiceExtractorVariantsAndTagStripping() {
        let tagged = """
        她把茶杯推到你面前，抬眼笑了笑。
        <choices>
        1. 接过茶杯道谢
        2. 追问刚才的暗号
        3. 保持沉默观察四周
        </choices>
        """
        XCTAssertEqual(ChoiceExtractor.stripChoiceTags(from: tagged), "她把茶杯推到你面前，抬眼笑了笑。")
        XCTAssertEqual(ChoiceExtractor.extract(from: tagged), ["接过茶杯道谢", "追问刚才的暗号", "保持沉默观察四周"])

        let hud = """
        <sherry_hud>
        时间：黄昏
        选项1：敲门确认
        选项2：绕去后窗
        选项3：先记下线索
        </sherry_hud>
        """
        XCTAssertEqual(ChoiceExtractor.extract(from: hud), ["敲门确认", "绕去后窗", "先记下线索"])

        let lettered = """
        雨越下越大。
        A. 撑伞走近
        B. 躲回廊下
        """
        XCTAssertEqual(ChoiceExtractor.extract(from: lettered), ["撑伞走近", "躲回廊下"])

        let prose = "她轻轻叹了口气，转身走进了图书馆。走廊里的灯闪烁了一下。"
        XCTAssertTrue(ChoiceExtractor.extract(from: prose).isEmpty)
    }

    @MainActor func testInteractiveChoiceModeLegacyDecodeAndPromptToggle() async throws {
        let legacySessionJSON = """
        {"id":"\(UUID().uuidString)","title":"旧会话","createdAt":"2026-01-01T00:00:00Z","updatedAt":"2026-01-01T00:00:00Z"}
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(ChatSession.self, from: Data(legacySessionJSON.utf8))
        XCTAssertFalse(decoded.interactiveChoiceMode)

        let store = TavernStore(storage: makeStorage())
        for _ in 0..<100 where !store.isLoaded { try await Task.sleep(nanoseconds: 20_000_000) }
        let card = CharacterCard(name: "测试向导")
        store.workspace = TavernWorkspaceData(characters: [card])
        let session = store.createSession(for: card)
        let offPrompt = try XCTUnwrap(store.previewAssembledContext(for: session.id, asCharacterId: card.id))
        XCTAssertFalse(offPrompt.messages.map(\.content).joined().contains("[互动选项协议]"))

        store.workspace.sessions[0].interactiveChoiceMode = true
        let onPrompt = try XCTUnwrap(store.previewAssembledContext(for: session.id, asCharacterId: card.id))
        XCTAssertTrue(onPrompt.messages.map(\.content).joined().contains("[互动选项协议]"))
    }
}
