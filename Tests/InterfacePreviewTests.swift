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
    }

    func testBundledIllustrationsUse32BitPixels() throws {
        for name in [DemoPortrait.wanqing.asset, DemoPortrait.chenzhou.asset, "MistHarbor"] {
            let image = try XCTUnwrap(UIImage(named: name)?.cgImage, name)
            XCTAssertEqual(image.bitsPerComponent, 8, name)
            XCTAssertEqual(image.bitsPerPixel, 32, name)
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
            let content = screen.environmentObject(store).environment(\.locale, Locale(identifier: "zh_CN"))
                .preferredColorScheme(.dark)
            let host = UIHostingController(rootView: content)
            window.rootViewController = host
            window.layoutIfNeeded()
            try await Task.sleep(nanoseconds: 550_000_000)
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
        let question = ChatMessage(role: .user, senderName: "旅人", content: "刚才的钟声，你听到了吗？")
        let reply = ChatMessage(parentId: question.id, role: .assistant, senderName: "陆沉舟",
                                speakerCharacterId: store.workspace.characters.last?.id,
                                content: "第十三声。\n\n拿好你的怀表，跟我来。")
        let instant = ChatSession(title: "雾港的钟声", characterIds: [try XCTUnwrap(store.workspace.characters.last?.id)],
                                  messages: [question, reply], instantChat: true)
        store.workspace.sessions.append(instant)
        let width = min(window.bounds.width * 0.82, 326)
        try await capture("sessions", LeftDrawerView(onSelectSession: { _ in }, onNewSingleChat: {},
            onNewGroupChat: {}, onImportHistory: {}, onOpenRoute: { _ in })
            .frame(width: width).background(TavoPalette.drawerDark.ignoresSafeArea()))
        try await capture("controls", RightSessionDrawerView(sessionId: sample.id, onCloseDrawer: {},
            onJumpToMessage: { _ in }).frame(width: width).background(TavoPalette.drawerDark.ignoresSafeArea()))
        store.workspace.activeSessionId = instant.id
        try await capture("instant", MainTabView())
        let group = ChatSession(title: "雨夜的星灯酒馆", characterIds: store.workspace.characters.map(\.id),
                                isGroupChat: true, messages: sample.messages,
                                themeId: store.workspace.themes[1].id)
        store.workspace.sessions.append(group)
        store.workspace.activeSessionId = group.id
        try await capture("group", MainTabView())
    }
}
