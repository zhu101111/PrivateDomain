import XCTest
@testable import PrivateDomain

final class ThemeMixerTests: XCTestCase {
    func testAllCombinationsRoundTrip() throws {
        let looks = ChatLook.allCases
        for index in 0..<243 {
            var mix = ChatMix(looks[index % 3])
            mix.bubbles = looks[index / 3 % 3]
            mix.type = looks[index / 9 % 3]
            mix.composer = looks[index / 27 % 3]
            mix.avatar = looks[index / 81 % 3]
            let original = mix
            let theme = original.theme
            mix = original.normalized
            if original.bubbles == .blue {
                XCTAssertEqual(mix, ChatMix(.blue))
            } else {
                XCTAssertFalse([mix.background, mix.type, mix.composer, mix.avatar].contains(.blue))
            }
            var legacy = theme
            legacy.mix = original
            let restored = try JSONDecoder().decode(ChatTheme.self, from: JSONEncoder().encode(legacy))
            XCTAssertEqual(restored.mix, mix)
            XCTAssertEqual(restored.id, theme.id)
            XCTAssertNotEqual(theme.id, mix.theme.id)
            XCTAssertEqual(theme.backgroundHex, mix.background.palette.backgroundHex)
            XCTAssertEqual(theme.userBubbleHex, mix.bubbles.palette.userBubbleHex)
            XCTAssertEqual(theme.fontSize, mix.type.palette.fontSize)
            XCTAssertEqual(theme.inputRadius, mix.composer.radius)
            XCTAssertEqual(theme.avatarShape, mix.avatar.palette.avatarShape)
            let data = try JSONEncoder().encode(theme)
            XCTAssertEqual(try JSONDecoder().decode(ChatTheme.self, from: data).mix, mix)
        }
    }

    func testLegacyThemeWithoutMix() throws {
        let data = try JSONEncoder().encode(ChatTheme(name: "Legacy"))
        XCTAssertNil(try JSONDecoder().decode(ChatTheme.self, from: data).mix)
    }

    func testNaturalParagraphs() {
        XCTAssertEqual(ChatParagraphs.parts("雨停了。走吧！\r\n \n\n  等等…\n"), ["雨停了。走吧！", "等等…"])
        XCTAssertEqual(ChatParagraphs.parts(" \n "), [])
        XCTAssertNil(ChatParagraphs.parts("<div>状态\n数据</div>"))
        XCTAssertNil(ChatParagraphs.parts("~~~swift\nlet a = 1\n~~~"))
    }

    func testSpeechOnly() {
        XCTAssertEqual(ChatParagraphs.parts("她回过头。\n「雨停了。」\n她笑了。「走吧。」"), ["雨停了。", "走吧。"])
        XCTAssertEqual(ChatParagraphs.parts("（抬手）我刚到家\n*微笑*"), ["我刚到家"])
        XCTAssertEqual(ChatParagraphs.parts("「你到了吗", streaming: true), ["你到了吗"])
    }

    func testInstantChatRequiresExplicitCreation() throws {
        let blue = ChatTheme.instantPreset
        let regular = ChatMix(.ink).theme
        let options = [blue, regular]
        XCTAssertNil(ChatStart.standard.selectedID(defaultID: blue.id, themes: options))
        XCTAssertNil(ChatStart.saved(blue.id).selectedID(defaultID: nil, themes: options))
        XCTAssertNil(ChatStart.instant.selectedID(defaultID: regular.id, themes: options))
        XCTAssertEqual(ChatStart.saved(regular.id).selectedID(defaultID: nil, themes: options), regular.id)
        var chat = ChatSession(title: "Test", characterIds: [], instantChat: true)
        chat.themeId = regular.id
        let encoded = try JSONEncoder().encode(chat)
        XCTAssertTrue(try JSONDecoder().decode(ChatSession.self, from: encoded).instantChat)
        var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        legacy.removeValue(forKey: "instantChat")
        legacy["themeId"] = blue.id.uuidString
        let old = try JSONDecoder().decode(ChatSession.self, from: JSONSerialization.data(withJSONObject: legacy))
        XCTAssertFalse(old.instantChat)
    }
}
