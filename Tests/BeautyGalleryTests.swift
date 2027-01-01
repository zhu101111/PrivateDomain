import XCTest
import UIKit
@testable import PrivateDomain

final class BeautyGalleryTests: XCTestCase {
    private func storage() -> StorageService {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return StorageService(customRoot: root)
    }

    func testMissingGalleryInWorkspaceAndV1Backup() throws {
        let json = #"{"schemaVersion":2,"characters":[],"globalVariables":{"a":"b"}}"#
        let ws = try StorageService.decodeWorkspaceFile(TavernWorkspaceData.self, data: Data(json.utf8))
        XCTAssertEqual(ws.gallery, BeautyGallery())
        XCTAssertEqual(ws.schemaVersion, 2)
        let old = #"{"format":"privatedomain_backup_v1","workspace":\#(json),"embeddedMediaBase64":{}}"#
        let bundle = try StorageService.decodeWorkspaceFile(TavernBackupBundle.self, data: Data(old.utf8))
        XCTAssertEqual(bundle.workspace.gallery, BeautyGallery())
        XCTAssertEqual(bundle.workspace.globalVariables["a"], "b")
    }

    func testLegacyImagesAreRegisteredOnceAndVideosStayWithCards() {
        let asset = CharacterAssetReference(type: "image", name: "剧情插图", localFileName: "a.png")
        let other = CharacterAssetReference(localFileName: "b.png")
        let video = CharacterAssetReference(ext: "mov", localFileName: "v.mov")
        let a = CharacterCard(name: "甲", assets: [asset, other, video])
        let b = CharacterCard(name: "乙", assets: [other])
        let c = CharacterCard(name: "丙", assets: [other])
        var ws = TavernWorkspaceData(characters: [a, b], deletedCharacters: [c])
        ws.migrateGallery()
        XCTAssertEqual(ws.gallery.items.map(\.fileName), ["a.png", "b.png"])
        XCTAssertTrue(ws.gallery.items[0].useAsSceneArt)
        XCTAssertFalse(ws.gallery.items[1].useAsSceneArt)
        XCTAssertEqual(ws.gallery.items[1].boundCharacterIds, [a.id, b.id])
        XCTAssertEqual(ws.gallery.items[1].formerCharacterNames, ["丙"])
        XCTAssertEqual(ws.characters[0].assets, [asset, other, video])
        ws.gallery.items.removeFirst()
        ws.migrateGallery()
        XCTAssertEqual(ws.gallery.items.count, 1)
    }

    @MainActor func testDeleteAndEmptyTrashKeepGalleryAndOtherBindings() async throws {
        let svc = storage()
        let store = TavernStore(storage: svc)
        for _ in 0..<100 where !store.isLoaded { try await Task.sleep(nanoseconds: 30_000_000) }
        let a = CharacterCard(name: "甲")
        let b = CharacterCard(name: "乙")
        let name = try XCTUnwrap(svc.saveMedia(Data([1, 2])))
        store.workspace = TavernWorkspaceData(characters: [a, b])
        store.workspace.gallery.items = [GalleryPhoto(fileName: name, boundCharacterIds: [a.id, b.id])]
        store.deleteCharacter(id: a.id)
        store.deleteCharacter(id: b.id)
        store.emptyTrash()
        store.cleanupUnusedMedia()
        let photo = try XCTUnwrap(store.workspace.gallery.items.first)
        XCTAssertTrue(photo.boundCharacterIds.isEmpty)
        XCTAssertEqual(photo.formerCharacterNames, ["甲", "乙"])
        XCTAssertNotNil(svc.mediaURL(for: name))
        await store.flushPendingChanges()
        XCTAssertEqual(try svc.loadWorkspace()?.gallery.items.first?.id, photo.id)
    }

    @MainActor func testCharXForceRescanAddsMissingAssetsWithoutReplacingVideosOrRepeating() async throws {
        let svc = storage()
        let store = TavernStore(storage: svc)
        for _ in 0..<100 where !store.isLoaded { try await Task.sleep(nanoseconds: 30_000_000) }
        let video = CharacterAssetReference(ext: "mp4", localFileName: "legacy.mp4")
        let card = CharacterCard(name: "合并测试", description: "夜景", assets: [video])
        store.workspace = TavernWorkspaceData(characters: [card])
        store.workspace.migrateGallery()
        let json = try TavernFormatParser.exportCharacterJSONData(card, embeddedLorebook: nil)
        let archive = ZipArchiveCodec.createArchive(entries: [
            ZipEntry(path: "card.json", data: json),
            ZipEntry(path: "assets/images/harbor.png", data: PNGChunkCodec.makePlaceholderAvatarPNG(title: "月"))
        ])
        try archive.write(to: svc.subfolderURL(.characters).appendingPathComponent("harbor.charx"))
        for _ in 0..<2 { _ = store.scanDedicatedFolders(forceRescan: true) }
        XCTAssertEqual(store.workspace.characters.count, 1)
        XCTAssertEqual(store.workspace.characters[0].assets.count, 2)
        XCTAssertEqual(store.workspace.characters[0].assets.first, video)
        XCTAssertEqual(store.workspace.gallery.items.count, 1)
        XCTAssertEqual(store.workspace.gallery.items.first?.useAsSceneArt, false)
        XCTAssertEqual(store.workspace.gallery.items.first?.boundCharacterIds, [card.id])
        await store.flushPendingChanges()
    }

    func testOriginalBytesAndHashDeduplication() async throws {
        let svc = storage()
        let png = try XCTUnwrap(UIImage(named: "Wanqing")?.pngData())
        let result = try await GalleryMediaService.shared.save(png, compact: false, excluding: [], storage: svc)
        let photo = try XCTUnwrap(result)
        let hash = try XCTUnwrap(photo.contentHash)
        XCTAssertEqual(hash.count, 64)
        XCTAssertEqual(svc.loadMediaData(fileName: photo.fileName), png)
        XCTAssertEqual(photo.fileSizeBytes, Int64(png.count))
        XCTAssertFalse(photo.useAsSceneArt || photo.useAsWallpaper)
        let again = try await GalleryMediaService.shared.save(png, compact: false, excluding: [hash], storage: svc)
        XCTAssertNil(again)
        XCTAssertEqual(svc.computeStats().mediaFileCount, 1)
    }

    func testCompactModeKeeps4KDetailAndLowResolutionIsNotUpscaled() async throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let svc = storage()
        for width in [480, 4608] {
            let bounds = CGRect(x: 0, y: 0, width: CGFloat(width), height: 160)
            let png = UIGraphicsImageRenderer(bounds: bounds, format: format).pngData { context in
                UIColor.cyan.setFill()
                context.fill(bounds)
            }
            let result = try await GalleryMediaService.shared.save(png, compact: true, excluding: [], storage: svc)
            let photo = try XCTUnwrap(result)
            XCTAssertEqual(photo.pixelWidth, min(4096, width))
            XCTAssertTrue(photo.fileName.hasSuffix(".jpg") || photo.fileName.hasSuffix(".jpeg"))
            let url = try XCTUnwrap(svc.mediaURL(for: photo.fileName))
            let thumbnail = await GalleryImageLoader.shared.image(at: url, pixels: 560)
            XCTAssertLessThanOrEqual(try XCTUnwrap(thumbnail?.cgImage?.width), 560)
        }
    }

    func testSceneAndWallpaperMustOptInAndMatchCurrentCharacters() {
        let a = UUID(), b = UUID()
        let plain = GalleryPhoto(fileName: "a.png", boundCharacterIds: [a])
        let scene = GalleryPhoto(fileName: "s.png", boundCharacterIds: [a], useAsSceneArt: true)
        let wall = GalleryPhoto(fileName: "b.png", boundCharacterIds: [b], useAsWallpaper: true)
        let shared = GalleryPhoto(fileName: "c.png", boundCharacterIds: [a,b], useAsSceneArt: true)
        var gallery = BeautyGallery(items: [plain, scene, wall, shared])
        XCTAssertEqual(gallery.sceneArt(for: [b]), [shared])
        XCTAssertEqual(gallery.sceneArt(for: [a,b]), [scene, shared])
        XCTAssertEqual(gallery.wallpaper.intervalSeconds, 120)
        XCTAssertEqual(gallery.wallpapers(for: [b]), [])
        gallery.wallpaper.enabled = true
        XCTAssertEqual(gallery.wallpapers(for: [a]), [])
        XCTAssertEqual(gallery.wallpapers(for: [a,b]), [wall])
        gallery.wallpaper.fallbackToAll = true
        XCTAssertEqual(gallery.wallpapers(for: [a]), [wall])
        gallery.wallpaper.scope = .allSelected
        XCTAssertEqual(gallery.wallpapers(for: []), [wall])
    }

    @MainActor func testInsertionKeepsReadingArtOutOfComposerAndCleanupProtectsMessage() async throws {
        let svc = storage()
        let store = TavernStore(storage: svc)
        for _ in 0..<100 where !store.isLoaded { try await Task.sleep(nanoseconds: 30_000_000) }
        let card = CharacterCard(name: "乙")
        let reply = ChatMessage(role: .assistant, senderName: "乙", content: "夜色")
        let room = ChatSession(title: "灯火", characterIds: [card.id], messages: [reply])
        store.workspace = TavernWorkspaceData(characters: [card], sessions: [room])
        let name = try XCTUnwrap(svc.saveMedia(Data([7])))
        let photo = GalleryPhoto(fileName: name, boundCharacterIds: [card.id])
        store.workspace.gallery.items = [photo]
        XCTAssertThrowsError(try store.insertScenePhoto(photo.id, in: room.id, target: SceneTarget(reply)))
        store.workspace.gallery.items[0].useAsSceneArt = true
        try store.insertScenePhoto(photo.id, in: room.id, target: SceneTarget(reply))
        store.deletePhotos([photo.id])
        store.cleanupUnusedMedia()
        XCTAssertTrue(store.drafts.images.isEmpty)
        XCTAssertTrue(store.workspace.sessions[0].messages[0].imageFileNames.isEmpty)
        XCTAssertEqual(store.workspace.sessions[0].messages[0].sceneFiles, [name])
        XCTAssertNotNil(svc.mediaURL(for: name))
        await store.flushPendingChanges()
    }

    func testGalleryOnlyReferenceAndRemapOnCollision() throws {
        let svc = storage()
        let old = try XCTUnwrap(svc.saveMedia(Data([1])))
        var ws = TavernWorkspaceData()
        ws.gallery.items = [GalleryPhoto(fileName: old)]
        XCTAssertEqual(svc.collectReferencedMedia(in: ws), [old])
        let backup = TavernBackupBundle(workspace: ws, embeddedMediaBase64: [old: Data([2]).base64EncodedString()])
        let restored = try svc.installBackup(backup, preserveOriginal: false)
        let new = try XCTUnwrap(restored.gallery.items.first?.fileName)
        XCTAssertNotEqual(new, old)
        XCTAssertEqual(svc.loadMediaData(fileName: old), Data([1]))
        XCTAssertEqual(svc.loadMediaData(fileName: new), Data([2]))
    }

    func testBackupToggleAndStreamedLargeOriginal() throws {
        let svc = storage()
        let bytes = Data(repeating: 211, count: 8 * 1024 * 1024 + 7)
        let original = try XCTUnwrap(svc.saveMedia(bytes))
        let avatar = try XCTUnwrap(svc.saveMedia(Data([7,8])))
        var ws = TavernWorkspaceData()
        var card = CharacterCard(name: "甲")
        card.avatarFileName = avatar
        ws.characters = [card]
        ws.gallery.items = [GalleryPhoto(fileName: original, note: "local-gallery-only"), GalleryPhoto(fileName: avatar)]
        let off = try svc.exportBackupData(workspace: ws, includeAPIKeys: false)
        let small = try StorageService.decodeWorkspaceFile(TavernBackupBundle.self, data: off)
        XCTAssertTrue(small.workspace.gallery.items.isEmpty)
        XCTAssertEqual(Set(small.embeddedMediaBase64.keys), [avatar])
        let url = try svc.exportBackupFile(workspace: ws, includeAPIKeys: false, includeGalleryInBackup: true)
        let large = try StorageService.readBackup(at: url)
        XCTAssertEqual(large.mediaCount, 2)
        XCTAssertEqual(large.workspace.gallery.items.first?.note, "local-gallery-only")
        let other = storage()
        _ = try other.installBackup(large, preserveOriginal: false)
        XCTAssertEqual(other.loadMediaData(fileName: original), bytes)
        XCTAssertEqual(other.loadMediaData(fileName: avatar), Data([7,8]))
    }

    func testPartialRestorePreservesLocalOnlyPhotosBeforeCleanup() throws {
        let svc = storage()
        let name = try XCTUnwrap(svc.saveMedia(Data([1, 2, 3])))
        let card = CharacterCard(name: "旧角色")
        var local = TavernWorkspaceData(characters: [card])
        local.gallery.items = [GalleryPhoto(fileName: name, boundCharacterIds: [card.id])]
        let backup = TavernBackupBundle(workspace: TavernWorkspaceData())
        let restored = try svc.installBackup(backup, preserveOriginal: false, local: local)
        XCTAssertEqual(restored.gallery.items.first?.formerCharacterNames, [card.displayName])
        XCTAssertEqual(restored.gallery.items.first?.boundCharacterIds, [])
        XCTAssertEqual(svc.cleanupOrphanMedia(referencedFileNames: svc.collectReferencedMedia(in: restored)), 0)
        XCTAssertNotNil(svc.mediaURL(for: name))
    }

    func testResolutionThresholdsAndCategoryRemoval() {
        var photo = GalleryPhoto(fileName: "test.png", pixelWidth: 800, pixelHeight: 600)
        XCTAssertEqual(photo.resolutionLabel, "800×600")
        photo.pixelHeight = 1920
        XCTAssertEqual(photo.resolutionLabel, "2K")
        photo.pixelWidth = 3200
        XCTAssertEqual(photo.resolutionLabel, "4K")
        let tag = GalleryCategory(name: "港口")
        photo.categoryIds = [tag.id]
        var gallery = BeautyGallery(items: [photo], categories: [tag])
        gallery.removeCategory(tag.id)
        XCTAssertEqual(gallery.items.first?.categoryIds, [])
    }
}
