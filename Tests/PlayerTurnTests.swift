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
        XCTAssertNotNil(s.prepareUserReply(revised.id))
        XCTAssertNil(s.prepareUserReply(original.id))
        s.appendTreeMessage(ChatMessage(role: .assistant, senderName: "甲", content: "新回答"))
        XCTAssertNotNil(s.prepareUserReply(revised.id))
        XCTAssertEqual(s.activeLeafMessageId, revised.id)
        XCTAssertTrue(s.messages.contains { $0.content == "新回答" })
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
        let root = try XCTUnwrap(s.activeLeafMessageId)
        XCTAssertNotNil(s.prepareUserReply(root))
    }
}

final class DirectContinuationTests: XCTestCase {
    func testReplyFromOriginalUserPreservesOldPath() {
        var s = ChatSession(title: "分支", characterIds: [UUID()])
        let user = ChatMessage(role: .user, senderName: "我", content: "问题")
        s.appendTreeMessage(user)
        XCTAssertNotNil(s.prepareUserReply(user.id))
        let old = ChatMessage(role: .assistant, senderName: "甲", content: "旧答")
        s.appendTreeMessage(old)
        s.recordMemorySummary("旧答的记忆", sourceMsgId: old.id)
        XCTAssertNotNil(s.prepareUserReply(user.id))
        XCTAssertTrue(s.branchMemorySummary.isEmpty)
        s.appendTreeMessage(ChatMessage(role: .assistant, senderName: "甲", content: "新答"))
        XCTAssertEqual(s.messages.filter { $0.role == .user }.count, 1)
        XCTAssertEqual(s.activeBranchMessages().map(\.content), ["问题","新答"])
        s.switchBranch(toNodeId: old.id)
        XCTAssertEqual(s.activeBranchMessages().map(\.content), ["问题","旧答"])
    }

    func testInterruptedChunkPersistsAcrossReload() throws {
        var s = ChatSession(title: "断流", characterIds: [UUID()])
        let reply = ChatMessage(role: .assistant, senderName: "甲", content: "已显示")
        s.appendTreeMessage(reply)
        XCTAssertTrue(s.preserveInterruptedReply(reply.id, prefix: "", raw: "已显示和最后一段"))
        s = try JSONDecoder().decode(ChatSession.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(s.activeBranchMessages().last?.content, "已显示和最后一段")
        XCTAssertTrue(s.preserveInterruptedReply(reply.id, prefix: "已显示和最后一段", raw: "接着写"))
        XCTAssertTrue(s.messages.last?.content.hasSuffix("接着写") == true)
        let prefix = s.messages.last?.content ?? ""
        XCTAssertFalse(s.preserveInterruptedReply(reply.id, prefix: prefix, raw: "<think>只有思考</think>"))
        XCTAssertEqual(s.messages.last?.content, prefix)
    }

    @MainActor func testStoryPreemptsSummaryOnly() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = TavernStore(storage: StorageService(customRoot: dir))
        let id = UUID()
        let started = expectation(description: "memory started")
        let pending = Task {
            try await store.runMemoryRequest(in: id) {
                started.fulfill()
                try await Task.sleep(nanoseconds: 5_000_000_000)
                return LLMStreamDelta(contentDelta: "旧摘要", reasoningDelta: "")
            }
        }
        await fulfillment(of: [started], timeout: 3)
        store.isGeneratingSessionIds.insert(id)
        do { _ = try await pending.value; XCTFail("stale summary returned") }
        catch is CancellationError { }
        XCTAssertTrue(store.isGeneratingSessionIds.contains(id))
        do {
            _ = try await store.runMemoryRequest(in: id) {
                XCTFail("started memory during generation")
                return LLMStreamDelta(contentDelta: "", reasoningDelta: "")
            }
        } catch is CancellationError { }
    }
}
