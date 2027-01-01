import SwiftUI
import UIKit
import XCTest
@testable import PrivateDomain

/// Render the production screens against the bundled demo only, in an isolated container.
final class InterfacePreviewTests: XCTestCase {
    @MainActor func testDemoArtDoesNotReplaceStoredMedia() throws {
        var card = try XCTUnwrap(SampleDataFactory.makeInitialWorkspace().characters.first)
        XCTAssertEqual(card.displayPortrait, DemoPortrait.wanqing.rawValue)
        XCTAssertNil(card.avatarFileName)
        card.avatarFileName = "my-portrait.png"
        XCTAssertEqual(card.displayPortrait, card.avatarFileName)
        card.avatarFileName = nil
        card.sourceFormat = "png"
        XCTAssertNil(card.displayPortrait)
        for name in [DemoPortrait.wanqing.asset, DemoPortrait.chenzhou.asset, "MistHarbor"] {
            XCTAssertNotNil(UIImage(named: name), name)
        }
    }

    func testGreetingShowsNamesWithoutRunningStoryMacros() {
        let text = GreetingPreview.text("*{{char}}推开门。*\n\n你好，{{user}}。{{roll::1d6}}", character: "苏晚晴", user: "旅人")
        XCTAssertEqual(String(text.characters), "苏晚晴推开门。\n\n你好，旅人。{{roll::1d6}}")
    }

    func testChatAppearanceFollowsTheme() throws {
        var midnight = try XCTUnwrap(SampleDataFactory.makeInitialWorkspace().themes.first)
        XCTAssertTrue(midnight.showsHarbor)
        XCTAssertFalse(midnight.canvasIsLight)
        midnight.isBuiltIn = false
        XCTAssertFalse(midnight.showsHarbor)
        midnight.isBuiltIn = true
        midnight.backgroundImageFileName = "custom.png"
        XCTAssertFalse(midnight.showsHarbor)
        XCTAssertFalse(ChatTheme.instantPreset.showsHarbor)
        XCTAssertTrue(ChatTheme.instantPreset.canvasIsLight)
        XCTAssertTrue(ChatTheme.hasLightFill("#F4EFE6FF"))
        XCTAssertFalse(ChatTheme.hasLightFill("bad"))
    }

    @MainActor func testLiquidGlassPrimitivesRender() {
        let shimmer = LiquidShimmerText(text: "正在整理思绪…", baseColor: TavoPalette.champagne)
            .padding(12)
            .liquidGlass(in: Capsule())
        let shimmerImage = ImageRenderer(content: shimmer).uiImage
        XCTAssertNotNil(shimmerImage)

        let button = ChampagnePillButton(title: "开始新对话", icon: "bubble.left.and.bubble.right.fill", action: {})
            .frame(width: 240)
        let buttonImage = ImageRenderer(content: button).uiImage
        XCTAssertNotNil(buttonImage)
    }

    @MainActor func testWallpaperRendersAndManualAdvanceSkipsUnselectedImages() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let storage = StorageService(customRoot: root)
        let store = TavernStore(storage: storage)
        for _ in 0..<100 where !store.isLoaded { try await Task.sleep(nanoseconds: 30_000_000) }
        let id = UUID()
        let bounds = CGRect(x: 0, y: 0, width: 32, height: 32)
        for (index, color) in [UIColor.red, UIColor.green, UIColor.blue].enumerated() {
            let bytes = UIGraphicsImageRenderer(bounds: bounds).pngData { context in
                color.setFill()
                context.fill(bounds)
            }
            let name = try XCTUnwrap(storage.saveMedia(bytes))
            store.workspace.gallery.items.append(GalleryPhoto(fileName: name, boundCharacterIds: [id], useAsWallpaper: index != 1))
        }
        store.workspace.gallery.wallpaper = WallpaperSettings(enabled: true, intervalSeconds: 0, shuffle: false)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        defer { window.isHidden = true }
        let content = GalleryWallpaperView(characterIDs: [id], themeDim: 0).background(Color.green).environmentObject(store)
        window.rootViewController = UIHostingController(rootView: content)
        window.isHidden = false
        window.layoutIfNeeded()

        try await waitForChannel(0, in: window)
        store.wallpaperAdvance += 1
        try await waitForChannel(2, in: window)
    }

    @MainActor private func waitForChannel(_ channel: Int, in window: UIWindow) async throws {
        let sample = CGSize(width: 4, height: 4)
        let space = CGColorSpaceCreateDeviceRGB()
        let context = try XCTUnwrap(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8,
            bytesPerRow: 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue))
        let pixel = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        for _ in 0..<50 {
            try await Task.sleep(nanoseconds: 100_000_000)
            let image = UIGraphicsImageRenderer(size: sample).image { renderer in
                renderer.cgContext.translateBy(x: -window.bounds.midX, y: -window.bounds.midY)
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            context.draw(try XCTUnwrap(image.cgImage), in: CGRect(x: 0, y: 0, width: 1, height: 1))
            if pixel[channel] > 200 && pixel[1] < 50 && pixel[2 - channel] < 50 { return }
        }
        XCTFail("Expected image channel \(channel), saw RGB \(pixel[0]),\(pixel[1]),\(pixel[2])")
    }

    @MainActor func testPortraitUsesCorrectWorkspaceEvenWhenBothHaveTheSameFilename() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        defer { window.isHidden = true }
        let name = UUID().uuidString + ".png"
        for (channel, color) in [(0, UIColor.red), (2, UIColor.blue)] {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            let storage = StorageService(customRoot: root)
            let bounds = CGRect(x: 0, y: 0, width: 40, height: 40)
            let data = UIGraphicsImageRenderer(bounds: bounds).pngData { context in
                color.setFill()
                context.fill(bounds)
            }
            XCTAssertNotNil(storage.saveNamedMedia(data, fileName: name))
            let view = AvatarView(fileName: name, fallbackTitle: "V", size: 164, shape: .rounded, fillContainer: true)
                .frame(width: 120, height: 164).environment(\.avatarStorage, storage).ignoresSafeArea()
            window.rootViewController = UIHostingController(rootView: view)
            window.isHidden = false
            window.layoutIfNeeded()
            try await waitForChannel(channel, in: window)
        }
    }

    @MainActor func testSampleScreens() async throws {
        let temp = FileManager.default.temporaryDirectory
        let root = temp.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let store = TavernStore(storage: StorageService(customRoot: root))
        for _ in 0..<100 where !store.isLoaded {
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertTrue(store.isLoaded)
        store.workspace = SampleDataFactory.makeInitialWorkspace()
        let sample = try XCTUnwrap(store.workspace.sessions.first)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.overrideUserInterfaceStyle = .dark
        window.isHidden = false
        defer { window.isHidden = true }

        @MainActor func capture<V: View>(_ name: String, _ screen: V) async throws {
            let content = screen.environmentObject(store).environment(\.avatarStorage, store.storage).environment(\.locale, Locale(identifier: "zh_CN"))
                .preferredColorScheme(.dark)
            let host = UIHostingController(rootView: content)
            window.rootViewController = host
            window.layoutIfNeeded()
            try await Task.sleep(nanoseconds: name.hasPrefix("gallery-chat") ? 1_500_000_000 : 550_000_000)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 2
            let png = UIGraphicsImageRenderer(bounds: window.bounds, format: format).pngData { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            XCTAssertGreaterThan(png.count, 10_000)
            try png.write(to: temp.appendingPathComponent("PrivateDomain-UI-\(name).png"))
        }

        try await capture("chat", MainTabView())
        try await capture("library", CharacterLibraryView(onDismiss: {}, onStartSession: { _ in }))
        try await capture("detail", NavigationStack {
            CharacterDetailView(characterId: store.workspace.characters[0].id, onStartSession: { _ in })
        })
        try await capture("more", MoreHubView(onDismiss: {}, onStartSession: { _ in }))
        var relay = APIConnection(name: "自定义接口", baseURL: "https://example.org/v1", modelName: "deepseek-v4.1-flash-1214")
        relay.exactChatEndpoint = true
        try await capture("chat-endpoint", APIConnectionEditorSheet(connection: relay))
        try await capture("studio-start", NavigationStack { WebSearchView(mode: .card) })
        let demo = APIConnection(name: "演示", baseURL: "https://api.deepseek.com", modelName: "deepseek-flash")
        store.workspace.apiConnections.append(demo)
        let style = StudioPreset(name: "叙事留白", instructions: "用动作和对话展现性格，给对方留出选择。开场白控制在三句以内。")
        store.workspace.studio.upsert(StudioPreset(name: "原作考据", instructions: "优先查阅原作，区分史料、传闻与演绎。列出资料来源。"))
        store.workspace.studio.upsert(style)
        for (offset, name) in ["潮汐表与港口旧地图", "深夜电台的主持人", "灯塔守夜人", "雾港的修钟师"].enumerated() {
            let mode: StudioMode = offset == 0 ? .search : .card
            var chat = StudioConversation(mode: mode, name: name)
            chat.options.select(demo)
            chat.updatedAt = Calendar.current.date(byAdding: .day, value: [-4, -1, 0, 0][offset], to: Date())!
            chat.turns = [SearchTurn(question: name, answer: "演示回答", status: "演示", complete: true)]
            if offset == 3 {
                chat.options.presetID = style.id
                let source = try XCTUnwrap(URL(string: "https://example.org/clock"))
                chat.turns = [
                    SearchTurn(question: "想写一个住在雾港的修钟师，帮我查查老式座钟的构造。",
                               answer: "可以从擒纵机构写起。它让齿轮按固定的节奏转动，也让钟有了滴答声。", status: "已检测到联网查询",
                               activity: ["查阅座钟构造"], pages: [source], complete: true, presetName: style.name),
                    SearchTurn(question: "她只修停在午夜的钟。写张卡，开场白短一点。",
                               answer: "**姓名：** 林星澜\n**设定：** 雾港旧街最后一位修钟师。她的店只在午夜开门，只收停在十二点的钟。\n\n**开场白：** 她放下镊子，把座钟推回你面前。\n「你的钟没坏。你想回到哪一天？」",
                               status: "未检测到联网记录，请核对资料", complete: true, presetName: style.name)
                ]
            }
            store.workspace.studio.save(chat)
        }
        let current = try XCTUnwrap(store.workspace.studio.current(.card))
        try await capture("studio-chat", NavigationStack { WebSearchView(mode: .card) })
        try await capture("studio-history", ZStack(alignment: .leading) {
            WebSearchView(mode: .card)
            Color.black.opacity(0.52).ignoresSafeArea()
            StudioHistory(current: current.id, open: { _ in }, create: { _ in }, close: {},
                          remove: { _ in }, rename: { _, _ in })
                .frame(width: min(window.bounds.width * 0.86, 360)).tint(TavoPalette.champagne)
        })
        try await capture("studio-presets", StudioPresets(selection: .constant(style.id)))
        store.workspace.apiConnections.removeLast()
        let question = ChatMessage(role: .user, senderName: "旅人", content: "刚才的钟声，你听到了吗？")
        let reply = ChatMessage(parentId: question.id, role: .assistant, senderName: "陆沉舟",
                                speakerCharacterId: store.workspace.characters.last?.id,
                                content: "第十三声。\n\n拿好你的怀表，跟我来。")
        let instant = ChatSession(title: "雾港的钟声", characterIds: [try XCTUnwrap(store.workspace.characters.last?.id)],
                                  messages: [question, reply], instantChat: true)
        store.workspace.sessions.append(instant)
        store.drafts.update("等钟声停了，我们再出发。", in: instant.id, director: false)
        var archive = ChatSession(title: "雾港旧事", characterIds: sample.characterIds)
        let exchanges = [
            ("苏晚晴", "码头的雾散了。我在灯塔下等你。", true),
            ("旅人", "你还记得那封没有署名的信吗？", false),
            ("苏晚晴", "记得。信封里夹了一张灯塔的旧照片，背面只写了一个日期。", false),
            ("旅人", "那晚我其实没有上船。我一直在灯塔里等，等到港口的灯全灭了。", true),
            ("苏晚晴", "那你一定也听见了。午夜十二点，灯塔顶楼传来的第十三声钟响。", true),
            ("旅人", "走吧，我们去灯塔看看。", false)
        ]
        for (index, entry) in exchanges.enumerated() {
            var msg = ChatMessage(role: index.isMultiple(of: 2) ? .assistant : .user,
                                  senderName: entry.0, content: entry.1,
                                  createdAt: Date().addingTimeInterval(Double(index - 6) * 420))
            msg.isBookmarked = entry.2
            archive.appendTreeMessage(msg)
        }
        store.workspace.sessions.append(archive)
        try await capture("history-search", SessionSearchSheet(sessionId: archive.id, query: "灯塔", onSelectMessage: { _ in }))
        try await capture("history-bookmarks", SessionSearchSheet(sessionId: archive.id, scope: .saved, onSelectMessage: { _ in }))
        try await capture("recovery", WorkspaceRecoveryView(detail: WorkspaceError.invalid.localizedDescription))
        let width = min(window.bounds.width * 0.82, 326)
        try await capture("sessions", LeftDrawerView(onSelectSession: { _ in }, onNewSingleChat: {},
            onNewGroupChat: {}, onImportHistory: {}, onOpenRoute: { _ in })
            .frame(width: width).background(TavoPalette.drawerDark.ignoresSafeArea()))
        try await capture("controls", RightSessionDrawerView(sessionId: sample.id, onCloseDrawer: {},
            onJumpToMessage: { _ in }).frame(width: width).background(TavoPalette.drawerDark.ignoresSafeArea()))
        store.workspace.activeSessionId = instant.id
        try await capture("instant", MainTabView())
        store.drafts.update("", in: instant.id, director: false)
        store.workspace.mediaServices.save(MediaTemplate.siliconFlow.make(.speech))
        store.workspace.mediaServices.save(MediaTemplate.local.make(.speech))
        store.workspace.mediaServices.save(MediaTemplate.siliconFlow.make(.image))
        try await capture("media-services", NavigationStack { APIConnectionListView(mediaKind: .speech) })
        var customImage = MediaTemplate.custom.make(.image)
        customImage.url = "https://example.org"
        customImage.key = "demo-key"
        try await capture("image-address", MediaEndpointEditor(customImage))
        customImage.url = try XCTUnwrap(customImage.suggestedImageURL).absoluteString
        try await capture("media-custom", MediaEndpointEditor(customImage))
        var native = customImage
        native.chooseImageModel("gemini-3.1-flash-image-preview")
        try await capture("gemini-switch", MediaEndpointEditor(native))
        native.useGeminiImage = true
        try await capture("gemini-native", MediaEndpointEditor(native))
        customImage.chooseImageModel("studio-image-v2")
        try await capture("image-models", ImageModelPicker(endpoint: customImage, fetch: { _ in
            Data(#"{"data":[{"id":"chat-demo"},{"id":"studio-image-v2"},{"id":"demo/landscape","type":"text-to-image"},{"id":"voice-demo"},{"id":"studio-image-fast"}]}"#.utf8)
        }, save: { _ in }))
        try await capture("media-voice", ChatMediaSheet(sessionID: instant.id,
            draft: MediaDraft(kind: .speech, text: reply.content, characterID: reply.speakerCharacterId), attach: nil))
        try await capture("media-prompt", ChatMediaSheet(sessionID: instant.id,
            draft: MediaDraft.scene(reply, displayed: "夜雾笼罩着旧码头，远处几盏灯把倒影投在平静的海面上。"), attach: nil))
        let harbor = try XCTUnwrap(UIImage(named: "MistHarbor")?.jpegData(compressionQuality: 0.78))
        try store.addScene(harbor, sessionID: instant.id, target: SceneTarget(reply))
        try await capture("media-scene", MainTabView())
        let group = ChatSession(title: "雨夜的星灯酒馆", characterIds: store.workspace.characters.map(\.id),
                                isGroupChat: true, messages: sample.messages,
                                themeId: store.workspace.themes[1].id)
        store.workspace.sessions.append(group)
        store.workspace.activeSessionId = group.id
        try await capture("group", MainTabView())
        let groupIndex = try XCTUnwrap(store.workspace.sessions.firstIndex { $0.id == group.id })
        store.workspace.sessions[groupIndex].deviceTimeEnabled = true
        try await capture("group-clock", RightSessionDrawerView(sessionId: group.id, onCloseDrawer: {},
            onJumpToMessage: { _ in }).frame(width: width).background(TavoPalette.drawerDark.ignoresSafeArea()))

        let cards = store.workspace.characters
        let tag = GalleryCategory(name: "雾港夜景")
        store.workspace.gallery.categories = [tag]
        for (i, asset) in ["Wanqing", "Chenzhou", "MistHarbor"].enumerated() {
            var data = try XCTUnwrap(UIImage(named: asset)?.pngData())
            if i == 0 {
                var card = cards[0].baseSnapshot
                card.firstMessage = "灯塔刚亮，陪我去码头走走吧。"
                data = try TavernFormatParser.exportCharacterPNG(card, avatarPNGData: data, embeddedLorebook: nil,
                    embeddedRegexScripts: [RegexScript(scriptName: "灯塔", findRegex: "light")])
            }
            let name = try XCTUnwrap(store.storage.saveMedia(data))
            var photo = GalleryPhoto(fileName: name)
            try GalleryMediaService.inspect(data).apply(to: &photo)
            photo.boundCharacterIds = i == 0 ? [cards[0].id] : i == 1 ? [] : Array(cards.prefix(2).map(\.id))
            photo.formerCharacterNames = i == 1 ? [cards[1].displayName] : []
            photo.isFavorite = i == 0
            photo.useAsSceneArt = i == 2
            photo.useAsWallpaper = i != 1
            photo.categoryIds = [tag.id]
            store.workspace.gallery.items.append(photo)
        }
        store.workspace.gallery.wallpaper.enabled = true
        let first = store.workspace.gallery.items[0]
        let slot = try await store.mountVersion(photoId: first.id, characterId: cards[0].id, label: "灯塔版", activate: true)
        XCTAssertEqual(store.workspace.characters[0].activeVersionId, slot)
        try await capture("versions-invite", AddCharacterToSessionSheet(sessionId: instant.id))
        try await capture("versions-group", DrawerCreateGroupSheet(initialSelections: [cards[0].id: cards[0].id, cards[1].id: cards[1].id]) { _, _, _, _, _ in })
        try await capture("versions-compare", VersionComparison(root: store.workspace.characters[0], slot: cards[0].id))
        try await capture("gallery-detail", NavigationStack {
            CharacterDetailView(characterId: cards[0].id, onStartSession: { _ in })
        })
        try await capture("gallery-library", CharacterLibraryView(onDismiss: {}, onStartSession: { _ in }))
        try await capture("gallery", BeautyGalleryView())
        try await capture("gallery-bindings", BeautyGalleryView(bindings: true))
        try await capture("gallery-viewer", FullscreenImageGalleryView(selection: GallerySelection(photos: store.workspace.gallery.items)))
        try await capture("gallery-import", GalleryImportView(characterID: cards[0].id))
        try await capture("gallery-edit", GalleryEditor(photos: store.workspace.gallery.items))
        try await capture("gallery-scenes", StudioGallery(cards: cards, sessionID: group.id,
            target: SceneTarget(reply), attach: { _ in }))
        store.workspace.gallery.wallpaper.shuffle = false
        try await capture("gallery-chat", MainTabView())
        try await capture("gallery-drawer", RightSessionDrawerView(sessionId: group.id, onCloseDrawer: {},
            onJumpToMessage: { _ in }).frame(width: width).background(TavoPalette.drawerDark.ignoresSafeArea()))
    }
}
