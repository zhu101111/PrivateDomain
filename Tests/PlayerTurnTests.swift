import XCTest
@testable import PrivateDomain

final class PlayerTurnTests: XCTestCase {
    func testPlayerContextUsesOnlyVisibleDialogue() {
        let branch = [
            ChatMessage(role: .assistant, senderName: "甲", content: "看见灯塔", reasoning: "非剧情", privateThought: "秘密"),
            ChatMessage(role: .assistant, senderName: "乙", content: "未入场", visibleTo: ["other"]),
            ChatMessage(role: .user, senderName: "我", content: "隐藏句", isHiddenFromPrompt: true),
            ChatMessage(role: .system, senderName: "系统", content: "隐藏指令")
        ]
        let messages = PlayerTurnWriter.prompt(persona: UserPersona(name: "旅人"), branch: branch)
        let text = messages.map(\.content).joined()
        XCTAssertTrue(text.contains("旅人"))
        XCTAssertTrue(text.contains("看见灯塔"))
        for forbidden in ["非剧情","秘密","未入场","隐藏句","隐藏指令"] { XCTAssertFalse(text.contains(forbidden)) }
    }

    func testOnlyStoryTextIsSent() throws {
        XCTAssertEqual(try PlayerTurnWriter.clean("<thought>旁人不可见</thought>我走上前。"), "我走上前。")
        XCTAssertThrowsError(try PlayerTurnWriter.clean("<think>分析</think>"))
        XCTAssertThrowsError(try PlayerTurnWriter.clean("{{setvar::x::1}}"))
        XCTAssertThrowsError(try PlayerTurnWriter.clean("<script>test()</script>"))
    }

    func testInterruptedMonologuesRoundTrip() throws {
        let parts = RegexEngine.extractThinking(from: "<thought>第一段\n\n回忆</thought>向前走。<thought>第二段", externalReasoning: "非剧情")
        XCTAssertEqual(parts.visibleContent, "向前走。")
        var message = ChatMessage(role: .assistant, senderName: "甲", content: parts.visibleContent, privateThought: parts.privateThought)
        message.appendSwipe("另一个走向")
        XCTAssertTrue(message.privateThought.isEmpty)
        message.currentSwipeIndex = 0
        let restored = try JSONDecoder().decode(ChatMessage.self, from: JSONEncoder().encode(message))
        let json = try JSONSerialization.data(withJSONObject: ["name": "甲", "mes": "向前走。", "extra": ["private_thought": restored.privateThought]] as [String: Any])
        let imported = try TavernFormatParser.parseChatJSONL(json)
        XCTAssertEqual(imported.messages.first?.privateThought, restored.privateThought)
        XCTAssertEqual(RegexEngine.monologues(restored.privateThought), ["第一段\n\n回忆", "第二段"])
    }
}
