import XCTest
@testable import PrivateDomain

final class WorkspaceRecoveryTests: XCTestCase {
    private func storage() -> StorageService {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return StorageService(customRoot: root)
    }

    @MainActor private func loadedStore(_ storage: StorageService) async throws -> TavernStore {
        let store = TavernStore(storage: storage)
        for _ in 0..<150 where !store.isLoaded && store.loadFailure == nil {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        return store
    }

    func testFirstLaunchLegacyDatesAndInvalidFilesAreDistinct() throws {
        let svc = storage()
        XCTAssertNil(try svc.loadWorkspace())
        for text in ["{", "{}", #"{"sessions":null}"#, #"{"schemaVersion":999,"sessions":[]}"#] {
            try Data(text.utf8).write(to: svc.workspaceFileURL)
            XCTAssertThrowsError(try svc.loadWorkspace())
        }
        let old = SampleDataFactory.makeInitialWorkspace()
        try JSONEncoder().encode(old).write(to: svc.workspaceFileURL)
        XCTAssertEqual(try svc.loadWorkspace()?.sessions.first?.id, old.sessions.first?.id)
    }

    func testDuplicateMessageIDsRejectedWithoutCrashingTree() throws {
        let msg = ChatMessage(role: .user, senderName: "我", content: "测试")
        let room = ChatSession(title: "重复", characterIds: [], messages: [msg, msg])
        let svc = storage()
        try svc.saveWorkspace(TavernWorkspaceData(sessions: [room]))
        XCTAssertThrowsError(try svc.loadWorkspace())
    }

    @MainActor func testBrokenPrimaryNeverAutosavesAndRecoveryPreservesBytes() async throws {
        let svc = storage()
        let broken = Data("damaged".utf8)
        try broken.write(to: svc.workspaceFileURL)
        let store = try await loadedStore(svc)
        XCTAssertFalse(store.isLoaded)
        XCTAssertNotNil(store.loadFailure)
        store.scheduleSave(immediately: true)
        await store.flushPendingChanges()
        XCTAssertEqual(try Data(contentsOf: svc.workspaceFileURL), broken)
        let data = SampleDataFactory.makeInitialWorkspace()
        try await store.restoreConfirmedBackup(TavernBackupBundle(workspace: data))
        XCTAssertTrue(store.isLoaded)
        XCTAssertEqual(try svc.loadWorkspace()?.sessions.first?.id, data.sessions.first?.id)
        let files = try FileManager.default.contentsOfDirectory(at: svc.dataDirectory, includingPropertiesForKeys: nil)
        let copy = try XCTUnwrap(files.first { $0.lastPathComponent.hasPrefix("workspace-unreadable-") })
        XCTAssertEqual(try Data(contentsOf: copy), broken)
    }

    @MainActor func testDraftsAreIsolatedPersistLocallyAndStayOutOfExports() async throws {
        let svc = storage()
        let store = try await loadedStore(svc)
        let id = try XCTUnwrap(store.currentActiveSessionId)
        let other = store.createSession(for: try XCTUnwrap(store.workspace.characters.first)).id
        store.drafts.update("draft-abc", in: id, director: false)
        store.drafts.update("order-def", in: id, director: true)
        store.drafts.images[id] = [Data([1, 2])]
        XCTAssertFalse(store.drafts.hasDraft(other))
        store.selectSession(id)
        for i in 0..<20 {
            store.drafts.update("latest-\(i)", in: other, director: false)
            store.scheduleSave()
        }
        await store.flushPendingChanges()
        let saved = try XCTUnwrap(svc.loadWorkspace())
        XCTAssertEqual(saved.localDrafts?[other]?.text, "latest-19")
        let reopened = try await loadedStore(svc)
        XCTAssertEqual(reopened.drafts.texts[id]?.text, "draft-abc")
        XCTAssertEqual(reopened.drafts.texts[id]?.director, "order-def")
        XCTAssertTrue(reopened.drafts.images.isEmpty)
        for keys in [true, false] {
            let data = try svc.exportBackupData(workspace: saved, includeAPIKeys: keys)
            let text = String(decoding: data, as: UTF8.self)
            XCTAssertFalse(text.contains("draft-abc") || text.contains("order-def") || text.contains("latest-19"))
        }
        reopened.deleteSession(id: id)
        reopened.emptyTrash()
        XCTAssertFalse(reopened.drafts.hasDraft(id))
        await reopened.flushPendingChanges()
    }

    @MainActor func testInvalidAttachmentKeepsDraftAndRollsBackPartialWrites() async throws {
        let svc = storage()
        let store = try await loadedStore(svc)
        let id = try XCTUnwrap(store.currentActiveSessionId)
        let count = store.workspace.sessions.first?.messages.count
        store.drafts.update("还没发送", in: id, director: false)
        store.drafts.images[id] = [Data([1, 2]), Data()]
        let sent = store.sendUserMessage(in: id, text: "还没发送", attachedImageData: store.drafts.images[id] ?? [])
        XCTAssertFalse(sent)
        XCTAssertEqual(store.drafts.texts[id]?.text, "还没发送")
        XCTAssertEqual(store.drafts.images[id]?.count, 2)
        XCTAssertEqual(store.workspace.sessions.first?.messages.count, count)
        XCTAssertEqual(svc.computeStats().mediaFileCount, 0)
        await store.flushPendingChanges()
    }

    @MainActor func testBulkAndOrdinaryImportsCannotReplaceWorkspace() async throws {
        let svc = storage()
        let store = try await loadedStore(svc)
        let original = try XCTUnwrap(store.currentActiveSessionId)
        let data = try svc.exportBackupData(workspace: TavernWorkspaceData(), includeAPIKeys: false)
        XCTAssertThrowsError(try store.importRawData(data, fileName: "backup.json"))
        try data.write(to: svc.subfolderURL(.characters).appendingPathComponent("backup.json"))
        XCTAssertEqual(store.scanDedicatedFolders().imported, 0)
        XCTAssertEqual(store.currentActiveSessionId, original)
        await store.flushPendingChanges()
    }

    func testRestoreValidatesFormatAndSanitizesEndpointAndFileNames() throws {
        let svc = storage()
        let url = svc.subfolderURL(.backups).appendingPathComponent("test.json")
        for text in [#"{"workspace":{"sessions":[]}}"#, #"{"format":"privatedomain_backup_v1","workspace":{}}"#] {
            try Data(text.utf8).write(to: url)
            XCTAssertThrowsError(try StorageService.readBackup(at: url))
        }
        var ws = SampleDataFactory.makeInitialWorkspace()
        ws.apiConnections[0].baseURL = "https://secret:secret@example.org/secret?key=secret#secret"
        ws.apiConnections[0].customHeaders = ["X-Key": "secret"]
        let data = try svc.exportBackupData(workspace: ws, includeAPIKeys: false)
        try data.write(to: url)
        let backup = try StorageService.readBackup(at: url)
        XCTAssertEqual(backup.workspace.apiConnections[0].baseURL, "https://example.org")
        XCTAssertTrue(backup.workspace.apiConnections[0].customHeaders.isEmpty)
        XCTAssertNil(svc.mediaURL(for: "../Data/workspace.json"))
        XCTAssertThrowsError(try svc.saveBackupToDedicatedFolder(data: Data(), fileName: "test.json"))
        XCTAssertEqual(try Data(contentsOf: url), data)
    }

    func testCollisionRemapsReferencesAndInvalidMediaAbortsRestore() throws {
        let svc = storage()
        var ws = SampleDataFactory.makeInitialWorkspace()
        let name = try XCTUnwrap(svc.saveMedia(Data([1])))
        ws.characters[0].avatarFileName = name
        ws.sessions[0].messages[0].sceneArt = ["0": [name]]
        try svc.saveWorkspace(ws)
        let original = try Data(contentsOf: svc.workspaceFileURL)
        var backup = TavernBackupBundle(workspace: ws, embeddedMediaBase64: [name: "!"])
        XCTAssertThrowsError(try svc.installBackup(backup, preserveOriginal: false))
        XCTAssertEqual(try Data(contentsOf: svc.workspaceFileURL), original)
        backup.embeddedMediaBase64[name] = Data([2]).base64EncodedString()
        let restored = try svc.installBackup(backup, preserveOriginal: false)
        let newName = try XCTUnwrap(restored.characters[0].avatarFileName)
        XCTAssertNotEqual(name, newName)
        XCTAssertEqual(restored.sessions[0].messages[0].sceneFiles, [newName])
        XCTAssertEqual(svc.loadMediaData(fileName: name), Data([1]))
        XCTAssertEqual(svc.loadMediaData(fileName: newName), Data([2]))
    }
}
