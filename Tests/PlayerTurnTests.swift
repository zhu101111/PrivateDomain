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

    func testRevisionPreservesOriginalAndExcludesFuture() throws {
        var s = ChatSession(title: "分支", characterIds: [UUID()])
        let original = ChatMessage(role: .user, senderName: "我", content: "旧问题", stateDigest: "旧状态", promptContentOverride: "过期提示", imageFileNames: ["photo.jpg"])
        s.appendTreeMessage(original)
        let answer = ChatMessage(role: .assistant, senderName: "甲", content: "原回答")
        s.appendTreeMessage(answer)
        s.recordMemorySummary("后续剧情", sourceMsgId: answer.id)
        XCTAssertTrue(s.reviseUserTurn(original.id, text: "新问题"))
        let revised = try XCTUnwrap(s.activeBranchMessages().last)
        XCTAssertEqual(s.activeBranchMessages().map(\.content), ["新问题"])
        XCTAssertEqual(revised.imageFileNames, ["photo.jpg"])
        XCTAssertNil(revised.promptContentOverride)
        XCTAssertTrue(revised.stateDigest.isEmpty)
        XCTAssertTrue(s.branchMemorySummary.isEmpty)
        XCTAssertNotNil(s.revisedReplyAnchor(revised.id))
        XCTAssertNil(s.revisedReplyAnchor(original.id))
        s.appendTreeMessage(ChatMessage(role: .assistant, senderName: "甲", content: "新回答"))
        XCTAssertNil(s.revisedReplyAnchor(revised.id))
        s = try JSONDecoder().decode(ChatSession.self, from: JSONEncoder().encode(s))
        s.switchBranch(toNodeId: original.id)
        XCTAssertEqual(s.activeBranchMessages().map(\.content), ["旧问题", "原回答"])
        XCTAssertEqual(s.branchMemorySummary, "后续剧情")
        s.switchBranch(toNodeId: revised.id)
        XCTAssertEqual(s.activeBranchMessages().map(\.content), ["新问题", "新回答"])
    }

    func testRevisionPreservesEarlierContextAndRejectsEmptyEdits() throws {
        var s = ChatSession(title: "修订", characterIds: [UUID()])
        s.appendTreeMessage(ChatMessage(role: .assistant, senderName: "甲", content: "开场"))
        let original = ChatMessage(role: .user, senderName: "我", content: "旧问题")
        s.appendTreeMessage(original)
        XCTAssertFalse(s.reviseUserTurn(original.id, text: "  "))
        XCTAssertFalse(s.reviseUserTurn(original.id, text: "旧问题"))
        XCTAssertTrue(s.reviseUserTurn(original.id, text: "新问题"))
        XCTAssertEqual(s.activeBranchMessages().map(\.content), ["开场", "新问题"])
        XCTAssertEqual(s.siblingBranches(of: original.id).count, 2)
    }

    func testRootRevisionDoesNotBecomeLegacyLinearHistory() throws {
        var s = ChatSession(title: "首条", characterIds: [UUID()])
        let original = ChatMessage(role: .user, senderName: "我", content: "第一版")
        s.appendTreeMessage(original)
        XCTAssertTrue(s.reviseUserTurn(original.id, text: "第二版"))
        s.ensureTreeAndStatesInitialized()
        XCTAssertEqual(s.activeBranchMessages().map(\.content), ["第二版"])
        XCTAssertNotNil(s.revisedReplyAnchor(try XCTUnwrap(s.activeLeafMessageId)))
    }
}
