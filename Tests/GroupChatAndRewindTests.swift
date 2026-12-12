import XCTest
@testable import PrivateDomain

private final class MockRewindCleanupHook: RewindExternalCleanupHook, @unchecked Sendable {
    let shouldFail: Bool
    private let lock = NSLock()
    private var recordedCalls: [(UUID, [UUID])] = []
    private var expectation: XCTestExpectation?

    init(shouldFail: Bool = false, expectation: XCTestExpectation? = nil) {
        self.shouldFail = shouldFail
        self.expectation = expectation
    }

    func cleanupDerivedVectorData(sessionId: UUID, deletedMessageIds: [UUID]) async throws {
        lock.lock()
        recordedCalls.append((sessionId, deletedMessageIds))
        let exp = expectation
        lock.unlock()
        exp?.fulfill()
        if shouldFail {
            throw NSError(domain: "VectorDBMock", code: 503, userInfo: [NSLocalizedDescriptionKey: "Mock vector DB unavailable"])
        }
    }

    func snapshotCalls() -> [(UUID, [UUID])] {
        lock.lock()
        defer { lock.unlock() }
        return recordedCalls
    }
}

final class GroupChatAndRewindTests: XCTestCase {

    func testPhysicalVisibilityIsolationAcrossRooms() {
        let ws = SampleDataFactory.makeInitialWorkspace()
        let alice = ws.characters[0]
        let bob = ws.characters[1]
        let persona = ws.personas[0]
        let preset = ws.presets[0]

        let secretLore = Lorebook(
            name: "密室情报",
            entries: [LorebookEntry(comment: "密码", keys: ["银匣子"], content: "银匣子密码是 7391。")]
        )

        var session = ChatSession(
            title: "跨房间隔离测试",
            characterIds: [alice.id, bob.id],
            isGroupChat: true,
            chatMode: .group,
            userCurrentScene: "书房",
            knownScenes: ["书房", "客厅"],
            sessionCharacters: [
                SessionCharacterState(characterId: alice.id, status: .alive, currentScene: "书房", isActive: true),
                SessionCharacterState(characterId: bob.id, status: .alive, currentScene: "客厅", isActive: true)
            ]
        )

        // User whispers about "银匣子" in 书房 -> ONLY user + Alice are present!
        let studyMsg = ChatMessage(
            role: .user,
            senderId: "user",
            senderName: persona.name,
            sceneId: "书房",
            content: "爱丽丝，我把银匣子藏在书架后面了。",
            visibleTo: session.visibleParticipantIds(inScene: "书房")
        )
        session.appendTreeMessage(studyMsg)

        XCTAssertTrue(studyMsg.visibleTo.contains(alice.id.uuidString))
        XCTAssertFalse(studyMsg.visibleTo.contains(bob.id.uuidString))

        let aliceProjection = ContextProjector.project(
            session: session,
            targetCharacter: alice,
            groupCharacters: [alice, bob],
            persona: persona,
            preset: preset,
            lorebooks: [secretLore],
            regexScripts: [],
            globalVariables: [:]
        )
        let bobProjection = ContextProjector.project(
            session: session,
            targetCharacter: bob,
            groupCharacters: [alice, bob],
            persona: persona,
            preset: preset,
            lorebooks: [secretLore],
            regexScripts: [],
            globalVariables: [:]
        )

        let alicePrompt = aliceProjection.messages.map(\.content).joined(separator: "\n")
        let bobPrompt = bobProjection.messages.map(\.content).joined(separator: "\n")

        XCTAssertTrue(alicePrompt.contains("银匣子"))
        XCTAssertTrue(alicePrompt.contains("7391"))
        XCTAssertFalse(bobPrompt.contains("银匣子"))
        XCTAssertFalse(bobPrompt.contains("7391"))
        XCTAssertEqual(bobProjection.includedHistoryCount, 0)
    }

    func testPrivateThoughtIsolationRoleRemappingAndUserMerging() {
        let ws = SampleDataFactory.makeInitialWorkspace()
        let alice = ws.characters[0]
        let bob = ws.characters[1]
        let persona = ws.personas[0]
        let preset = ws.presets[0]

        var session = ChatSession(
            title: "内心独白隔离测试",
            characterIds: [alice.id, bob.id],
            isGroupChat: true,
            chatMode: .group
        )
        let allVis = ["user", alice.id.uuidString, bob.id.uuidString]

        session.appendTreeMessage(ChatMessage(
            role: .user,
            senderId: "user",
            senderName: persona.name,
            sceneId: "default",
            content: "今晚的钥匙在谁手里？",
            visibleTo: allVis
        ))
        session.appendTreeMessage(ChatMessage(
            role: .assistant,
            senderId: alice.id.uuidString,
            senderName: alice.displayName,
            speakerCharacterId: alice.id,
            sceneId: "default",
            content: "我没见过钥匙呀。",
            privateThought: "钥匙就藏在我左衣袋里，绝不能让鲍勃发现。",
            visibleTo: allVis
        ))

        // Alice sees her own privateThought as assistant
        let aliceProj = ContextProjector.project(
            session: session,
            targetCharacter: alice,
            groupCharacters: [alice, bob],
            persona: persona,
            preset: preset,
            lorebooks: [],
            regexScripts: [],
            globalVariables: [:]
        )
        let aliceAssistantMsgs = aliceProj.messages.filter { $0.role == .assistant }
        XCTAssertEqual(aliceAssistantMsgs.count, 1)
        XCTAssertTrue(aliceAssistantMsgs[0].content.contains("<thought>钥匙就藏在我左衣袋里，绝不能让鲍勃发现。</thought>"))
        XCTAssertTrue(aliceAssistantMsgs[0].content.contains("我没见过钥匙呀。"))

        // Bob sees both Player and Alice mapped as .user, with Alice's privateThought completely stripped,
        // and consecutive .user messages merged cleanly by LLMClient.normalizeMessages
        let bobProj = ContextProjector.project(
            session: session,
            targetCharacter: bob,
            groupCharacters: [alice, bob],
            persona: persona,
            preset: preset,
            lorebooks: [],
            regexScripts: [],
            globalVariables: [:]
        )
        let bobCombined = bobProj.messages.map(\.content).joined(separator: "\n")
        XCTAssertFalse(bobCombined.contains("左衣袋"))
        XCTAssertTrue(bobCombined.contains("[\(alice.displayName)]: 我没见过钥匙呀。"))

        let normalized = LLMClient.normalizeMessages(bobProj.messages, ensureLeadingUserTurn: true)
        XCTAssertEqual(normalized.dialogue.count, 1)
        XCTAssertEqual(normalized.dialogue[0].role, .user)
        XCTAssertTrue(normalized.dialogue[0].content.contains("今晚的钥匙在谁手里？"))
        XCTAssertTrue(normalized.dialogue[0].content.contains("[\(alice.displayName)]: 我没见过钥匙呀。"))
    }

    func testPromptCachingStaticPrefixStaysStableAcrossSceneChanges() {
        let ws = SampleDataFactory.makeInitialWorkspace()
        let alice = ws.characters[0]
        let bob = ws.characters[1]
        let persona = ws.personas[0]
        let preset = ws.presets[0]

        var session = ChatSession(
            title: "缓存前缀测试",
            characterIds: [alice.id, bob.id],
            isGroupChat: true,
            chatMode: .group,
            userCurrentScene: "大厅",
            knownScenes: ["大厅", "露台"]
        )
        session.appendTreeMessage(ChatMessage(
            role: .user,
            senderName: persona.name,
            sceneId: "大厅",
            content: "我们走吧。",
            visibleTo: session.visibleParticipantIds(inScene: "大厅")
        ))

        let proj1 = ContextProjector.project(
            session: session,
            targetCharacter: alice,
            groupCharacters: [alice, bob],
            persona: persona,
            preset: preset,
            lorebooks: [],
            regexScripts: [],
            globalVariables: [:]
        )

        // Mutate dynamic live state (Bob dies, scene changes)
        session.userCurrentScene = "露台"
        session.sessionCharacters[0].currentScene = "露台"
        session.sessionCharacters[1].status = .dead

        let proj2 = ContextProjector.project(
            session: session,
            targetCharacter: alice,
            groupCharacters: [alice, bob],
            persona: persona,
            preset: preset,
            lorebooks: [],
            regexScripts: [],
            globalVariables: [:]
        )

        // Leading static system prompt MUST remain byte-for-byte identical for KV prefix cache hits!
        XCTAssertEqual(proj1.messages.first?.role, .system)
        XCTAssertEqual(proj1.messages.first?.content, proj2.messages.first?.content)
        // Dynamic scene info appears in the tail dialogue message
        XCTAssertTrue(proj2.messages.last?.content.contains("所在位置：露台") == true)
    }

    func testDirectorDecisionParsingAndHardTurnGuardInterception() {
        let ws = SampleDataFactory.makeInitialWorkspace()
        let alice = ws.characters[0]
        let bob = ws.characters[1]

        var session = ChatSession(
            title: "导演硬拦截测试",
            characterIds: [alice.id, bob.id],
            isGroupChat: true,
            chatMode: .group
        )
        let msg = ChatMessage(
            role: .user,
            senderName: "旅人",
            content: "鲍勃中弹倒地了。",
            visibleTo: ["user", alice.id.uuidString, bob.id.uuidString]
        )
        session.appendTreeMessage(msg)

        // Simulate a buggy Director that marks Bob dead YET hallucinates suggesting Bob as next speaker!
        let rawDirectorJSON = """
        ```json
        {
          "status_changes": [{"char_id": "\(bob.id.uuidString)", "new_status": "dead", "reason": "中弹身亡"}],
          "scene_changes": [{"char_id": "\(alice.id.uuidString)", "new_scene": "地下室", "reason": "躲避"}],
          "visibility_overrides": [],
          "suggested_next_speaker": "\(bob.id.uuidString)",
          "stop_turn": false
        }
        ```
        """

        guard let decision = DirectorEngine.parseDecision(from: rawDirectorJSON) else {
            XCTFail("Director JSON should parse cleanly")
            return
        }

        let nextSpeaker = GroupTurnGuard.applyDecision(
            decision,
            to: &session,
            settledMessageId: msg.id,
            characters: [alice, bob],
            activeScene: "default"
        )

        // Hard backend guard MUST block dead Bob from speaking!
        XCTAssertNil(nextSpeaker)
        XCTAssertEqual(session.characterState(for: bob.id).status, .dead)
        XCTAssertEqual(session.characterState(for: alice.id).currentScene, "地下室")

        // Verify direct manual click on dead Bob or off-scene Alice is also hard-blocked
        let bobVerdict = GroupTurnGuard.canSpeak(characterId: bob.id, in: session, activeScene: "default", characterName: bob.displayName)
        XCTAssertFalse(bobVerdict.allowed)
        XCTAssertTrue(bobVerdict.blockReason?.contains("死亡") == true)

        let aliceOffSceneVerdict = GroupTurnGuard.canSpeak(characterId: alice.id, in: session, activeScene: "default", characterName: alice.displayName)
        XCTAssertFalse(aliceOffSceneVerdict.allowed)
        XCTAssertTrue(aliceOffSceneVerdict.blockReason?.contains("地下室") == true)
    }

    func testTreeBranchingAndSwipeRollbackSynchronizeStates() {
        let ws = SampleDataFactory.makeInitialWorkspace()
        let alice = ws.characters[0]
        let bob = ws.characters[1]

        var session = ChatSession(
            title: "树分支与 Swipe 回滚",
            characterIds: [alice.id, bob.id],
            isGroupChat: true,
            chatMode: .group
        )

        let rootMsg = ChatMessage(role: .user, senderName: "旅人", content: "进入大厅", visibleTo: ["user", alice.id.uuidString, bob.id.uuidString])
        session.appendTreeMessage(rootMsg)

        // Branch A: Bob dies
        session.sessionCharacters[1].status = .dead
        var branchAMsg = ChatMessage(role: .assistant, senderName: alice.displayName, speakerCharacterId: alice.id, content: "分支A：鲍勃阵亡了")
        branchAMsg.stateSnapshot = session.captureCurrentStateSnapshot()
        // Add a second swipe on Branch A where Bob survived!
        session.sessionCharacters[1].status = .alive
        branchAMsg.appendSwipe("分支A候选2：鲍勃只是擦伤")
        branchAMsg.stateSnapshot = session.captureCurrentStateSnapshot()
        // Switch back to swipe 0 (Bob dead)
        branchAMsg.currentSwipeIndex = 0
        session.appendTreeMessage(branchAMsg, explicitParentId: rootMsg.id)
        session.syncStatesFromActiveBranch()
        XCTAssertEqual(session.characterState(for: bob.id).status, .dead)

        // Swipe to index 1 -> Bob revives!
        if let idx = session.messages.firstIndex(where: { $0.id == branchAMsg.id }) {
            session.messages[idx].currentSwipeIndex = 1
        }
        session.syncStatesFromActiveBranch()
        XCTAssertEqual(session.characterState(for: bob.id).status, .alive)

        // Create parallel Branch B from rootMsg where Alice is unconscious
        session.sessionCharacters[0].status = .unconscious
        session.sessionCharacters[1].status = .dead
        let branchBMsg = ChatMessage(
            role: .assistant,
            senderName: alice.displayName,
            speakerCharacterId: alice.id,
            content: "分支B：全员重伤",
            stateSnapshot: session.captureCurrentStateSnapshot()
        )
        session.appendTreeMessage(branchBMsg, explicitParentId: rootMsg.id)
        XCTAssertEqual(session.siblingBranches(of: branchBMsg.id).count, 2)
        XCTAssertEqual(session.characterState(for: alice.id).status, .unconscious)

        // Switch back to Branch A -> Alice alive again!
        session.switchBranch(toNodeId: branchAMsg.id)
        XCTAssertEqual(session.characterState(for: alice.id).status, .alive)
        XCTAssertEqual(session.activeBranchMessages().last?.id, branchAMsg.id)
    }

    func testFullRewindRestoresCharactersVariablesAndCascadesMemories() {
        let ws = SampleDataFactory.makeInitialWorkspace()
        let alice = ws.characters[0]
        let bob = ws.characters[1]

        var session = ChatSession(
            title: "完整回溯测试",
            characterIds: [alice.id, bob.id],
            isGroupChat: true,
            chatMode: .group,
            userCurrentScene: "酒馆",
            knownScenes: ["酒馆", "密室"],
            chatVariables: ["affection": "10", "hp": "100"]
        )

        // Turn 1: affection 10 -> 35, summary R1 bound to m1
        session.chatVariables["affection"] = "35"
        let m1 = ChatMessage(role: .user, senderName: "旅人", sceneId: "酒馆", content: "第一轮互动")
        session.appendTreeMessage(m1)
        session.recordMemorySummary("第一阶段记忆：好感度提升至35", sourceMsgId: m1.id)

        // Turn 2: Bob dies, Alice moves to 密室, affection -> 80, summary R2 bound to m2
        session.sessionCharacters[0].currentScene = "密室"
        session.sessionCharacters[1].status = .dead
        session.userCurrentScene = "密室"
        session.chatVariables["affection"] = "80"
        session.chatVariables["hp"] = "40"
        let m2 = ChatMessage(role: .assistant, senderName: alice.displayName, speakerCharacterId: alice.id, sceneId: "密室", content: "第二轮冲突：鲍勃倒下")
        session.appendTreeMessage(m2)
        session.recordMemorySummary("第二阶段记忆：鲍勃在密室阵亡", sourceMsgId: m2.id)

        XCTAssertEqual(session.memoryRecords.count, 2)

        // Rewind to before m2 (delete m2)
        let r1 = session.rewindToMessage(targetMessageId: m2.id, deleteTarget: true)
        XCTAssertEqual(r1.deletedMessageIds, [m2.id])
        XCTAssertEqual(r1.deletedMemoryCount, 1)
        XCTAssertFalse(r1.snapshotMissing)
        XCTAssertFalse(r1.restoredToInitial)
        XCTAssertEqual(session.characterState(for: bob.id).status, .alive)
        XCTAssertEqual(session.characterState(for: alice.id).currentScene, "酒馆")
        XCTAssertEqual(session.userCurrentScene, "酒馆")
        XCTAssertEqual(session.chatVariables["affection"], "35")
        XCTAssertEqual(session.chatVariables["hp"], "100")
        XCTAssertEqual(session.memoryRecords.count, 1)
        XCTAssertEqual(session.memorySummary, "第一阶段记忆：好感度提升至35")

        // Now rewind deleting m1 as well -> restores initialStateSnapshot completely!
        let r2 = session.rewindToMessage(targetMessageId: m1.id, deleteTarget: true)
        XCTAssertEqual(r2.deletedMessageIds, [m1.id])
        XCTAssertEqual(r2.deletedMemoryCount, 1)
        XCTAssertFalse(r2.snapshotMissing)
        XCTAssertTrue(r2.restoredToInitial)
        XCTAssertEqual(session.chatVariables["affection"], "10")
        XCTAssertEqual(session.memorySummary, "")
        XCTAssertTrue(session.memoryRecords.isEmpty)
    }

    func testLegacyArchiveRewindReturnsSnapshotMissingWithoutOverwritingState() throws {
        let charId = UUID()
        let m1Id = UUID()
        let m2Id = UUID()
        // Legacy JSON without stateSnapshotSwipes or initialStateSnapshot
        let legacyJSON = """
        {
          "title": "旧版存档",
          "characterIds": ["\(charId.uuidString)"],
          "messages": [
            {"id": "\(m1Id.uuidString)", "role": "user", "senderName": "旅人", "swipes": ["旧消息1"], "currentSwipeIndex": 0},
            {"id": "\(m2Id.uuidString)", "role": "assistant", "senderName": "苏晚晴", "swipes": ["旧消息2"], "currentSwipeIndex": 0}
          ]
        }
        """
        var session = try JSONDecoder().decode(ChatSession.self, from: Data(legacyJSON.utf8))
        XCTAssertNil(session.initialStateSnapshot)
        XCTAssertNil(session.messages[0].stateSnapshot)

        // Mutate live state manually
        session.sessionCharacters[0].status = .muted
        session.chatVariables["gold"] = "99"

        let result = session.rewindToMessage(targetMessageId: m2Id, deleteTarget: true)
        XCTAssertEqual(result.deletedMessageIds, [m2Id])
        XCTAssertTrue(result.snapshotMissing)
        // Must NOT overwrite live state when target snapshot is missing
        XCTAssertEqual(session.characterState(for: charId).status, .muted)
        XCTAssertEqual(session.chatVariables["gold"], "99")
    }

    @MainActor
    func testStoreRewindTriggersNonBlockingExternalCleanupHook() async {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let exp = expectation(description: "External vector cleanup hook invoked")
        let hook = MockRewindCleanupHook(shouldFail: true, expectation: exp)
        let store = TavernStore(storage: StorageService(customRoot: tempDir), externalRewindCleanupHook: hook)

        let char = store.workspace.characters[0]
        let created = store.createSession(for: char)
        let m1 = ChatMessage(role: .user, senderName: "旅人", content: "测试节点1")
        let m2 = ChatMessage(role: .assistant, senderName: char.displayName, speakerCharacterId: char.id, content: "测试节点2")
        if let idx = store.workspace.sessions.firstIndex(where: { $0.id == created.id }) {
            store.workspace.sessions[idx].appendTreeMessage(m1)
            store.workspace.sessions[idx].appendTreeMessage(m2)
        }

        let res = store.rewindToMessage(in: created.id, targetMessageId: m1.id, deleteTarget: false)
        XCTAssertEqual(res.deletedMessageIds, [m2.id])
        XCTAssertFalse(res.snapshotMissing)

        await fulfillment(of: [exp], timeout: 2.0)
        let calls = hook.snapshotCalls()
        XCTAssertEqual(calls.count, 1)
        XCTAssertEqual(calls[0].0, created.id)
        XCTAssertEqual(calls[0].1, [m2.id])
    }

    func testPrivateThoughtAndThinkingExtractedSeparately() {
        let raw = "<think>先推理一下动机</think>\n<thought>表面微笑，心里早已警惕。</thought>\n「请坐，茶刚沏好。」"
        let extracted = RegexEngine.extractThinking(from: raw)
        XCTAssertEqual(extracted.thinking, "先推理一下动机")
        XCTAssertEqual(extracted.privateThought, "表面微笑，心里早已警惕。")
        XCTAssertEqual(extracted.visibleContent, "「请坐，茶刚沏好。」")
    }

    func testUserExplicitHTMLTestRoutesToDedicatedHTMLModelAndDividesStoryRole() {
        // User explicitly asks for HTML in prompt, while story model outputs clean prose without HTML keywords
        XCTAssertTrue(AutoContinueMerger.shouldTriggerObjectiveVisualScene(
            "她微笑着把点单簿递给你，轻声报出今晚的三道甜点。",
            userPromptText: "测试一下，请用 html 给我画一个菜单"
        ))

        let ws = SampleDataFactory.makeInitialWorkspace()
        let htmlConnId = UUID()
        let session = ChatSession(
            title: "HTML分工测试",
            characterIds: [ws.characters[0].id],
            messages: [ChatMessage(role: .user, senderName: "旅人", content: "用 html 展示菜单")],
            htmlRendererConnectionId: htmlConnId
        )
        let proj = ContextProjector.project(
            session: session,
            targetCharacter: ws.characters[0],
            groupCharacters: [ws.characters[0]],
            persona: ws.personas[0],
            preset: ws.presets[0],
            lorebooks: [],
            regexScripts: [],
            globalVariables: [:]
        )
        XCTAssertTrue(proj.messages.first?.content.contains("[职责分工]") == true)
        XCTAssertTrue(proj.messages.first?.content.contains("严禁自己输出 HTML/CSS") == true)
    }
}
