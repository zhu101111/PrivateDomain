import XCTest
@testable import PrivateDomain

final class MemoryPlanTests: XCTestCase {
    func testFirstAndRepeatedThresholdsSurviveReload() throws {
        var chat = ChatSession(title: "test", characterIds: [UUID()])
        chat.firstSummaryTurn = 2
        chat.autoSummaryInterval = 1
        chat.appendTreeMessage(ChatMessage(role: .user, senderName: "我", content: "一"))
        XCTAssertFalse(MemoryPlan(chat).due)
        for word in ["二","三"] {
            chat.appendTreeMessage(ChatMessage(role: .user, senderName: "我", content: word))
        }
        XCTAssertTrue(MemoryPlan(chat).due)
        chat.recordMemorySummary("记录", sourceMsgId: chat.activeLeafMessageId)
        chat = try JSONDecoder().decode(ChatSession.self, from: JSONEncoder().encode(chat))
        XCTAssertEqual(chat.firstSummaryTurn, 2)
        XCTAssertEqual(MemoryPlan(chat).progress, 0)
        chat.appendTreeMessage(ChatMessage(role: .assistant, senderName: "甲", content: "接话"))
        XCTAssertFalse(MemoryPlan(chat).due)
        chat.appendTreeMessage(ChatMessage(role: .system, senderId: "scene", senderName: "场景", content: "雨停了"))
        XCTAssertTrue(MemoryPlan(chat).due)
        chat.longMemoryEnabled = false
        XCTAssertFalse(MemoryPlan(chat).due)
    }

    func testSummaryCapturesAllNewTurnsWithoutHiddenData() {
        var chat = ChatSession(title: "test", characterIds: [UUID()])
        chat.appendTreeMessage(ChatMessage(role: .user, senderName: "我", content: "已总结"))
        chat.recordMemorySummary("前文", sourceMsgId: chat.activeLeafMessageId)
        chat.appendTreeMessage(ChatMessage(role: .system, senderName: "隐私", content: "私密调度", isHiddenFromPrompt: true))
        for i in 1...50 {
            chat.appendTreeMessage(ChatMessage(role: .user, senderName: "我", content: "剧情\(i)结束<update>数值补丁</update>"))
        }
        let plan = MemoryPlan(chat)
        let chunks = MemoryPlan.batches(plan.pending, limit: 90)
        XCTAssertTrue(chunks.count > 1)
        XCTAssertTrue(chunks.allSatisfy { $0.count <= 90 })
        let text = chunks.joined()
        XCTAssertTrue(text.contains("剧情1结束"))
        XCTAssertTrue(text.contains("剧情50结束"))
        for omitted in ["私密调度","已总结","数值补丁"] { XCTAssertFalse(text.contains(omitted)) }
    }

    func testAppliedCognitionOverridesOldSummaryInLastCue() throws {
        let card = CharacterCard(name: "甲")
        var chat = ChatSession(title: "test", characterIds: [card.id])
        chat.memorySummary = "从未见过来客"
        chat.chatVariables["stat_data"] = #"{"信任":0}"#
        let field = CognitionEdit.Field(path: ["信任"], kind: .number, value: "88")
        XCTAssertTrue(chat.applyCognition(.init(target: card.id, belief: "来客是老友", change: field, requestedReply: false)))
        chat.appendTreeMessage(ChatMessage(role: .user, senderName: "我", content: "你好"))
        var preset = ChatPreset(name: "无记忆模块")
        preset.promptBlocks.removeAll { $0.kind == .memorySummary }
        let result = ContextProjector.project(session: chat, targetCharacter: card, groupCharacters: [card],
            persona: UserPersona(name: "我"), preset: preset, lorebooks: [], regexScripts: [], globalVariables: [:])
        XCTAssertTrue(result.messages.contains { $0.content.contains("从未见过来客") })
        let last = try XCTUnwrap(result.messages.last?.content)
        XCTAssertTrue(last.contains("来客是老友"))
        XCTAssertTrue(last.contains("信任 = 88"))
        chat.appendTreeMessage(ChatMessage(role: .assistant, senderName: "甲", speakerCharacterId: card.id, content: "欢迎回来"))
        XCTAssertTrue(CognitionEdit.pendingChanges(chat.activeBranchMessages(), target: card.id).isEmpty)
    }

    func testRewindUsesOnlyCurrentBranchProgress() {
        let card = UUID()
        var chat = ChatSession(title: "test", characterIds: [card])
        let root = ChatMessage(role: .user, senderName: "我", content: "开始")
        chat.appendTreeMessage(root)
        chat.appendTreeMessage(ChatMessage(role: .assistant, senderName: "甲", content: "答复"))
        chat.recordMemorySummary("旧分支", sourceMsgId: chat.activeLeafMessageId)
        chat.appendTreeMessage(ChatMessage(role: .assistant, senderName: "甲", content: "改答"), explicitParentId: root.id)
        XCTAssertNil(MemoryPlan(chat).anchor)
        XCTAssertEqual(MemoryPlan(chat).progress, 1)
        XCTAssertTrue(chat.branchMemorySummary.isEmpty)
    }
}
