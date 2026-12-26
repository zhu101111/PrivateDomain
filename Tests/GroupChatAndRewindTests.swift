import XCTest
@testable import PrivateDomain

private actor MockRewindCleanupHook: RewindExternalCleanupHook {
    let shouldFail: Bool
    private var recordedCalls: [(UUID, [UUID])] = []

    init(shouldFail: Bool = false) {
        self.shouldFail = shouldFail
    }

    func cleanupDerivedVectorData(sessionId: UUID, deletedMessageIds: [UUID]) async throws {
        recordedCalls.append((sessionId, deletedMessageIds))
        if shouldFail {
            throw NSError(domain: "VectorDBMock", code: 503, userInfo: [NSLocalizedDescriptionKey: "Mock vector DB unavailable"])
        }
    }

    func snapshotCalls() -> [(UUID, [UUID])] {
        return recordedCalls
    }
}

final class GroupChatAndRewindTests: XCTestCase {

    func testGroupPerspectiveSwitchAndSave() throws {
        let ws = SampleDataFactory.makeInitialWorkspace()
        let cast = Array(ws.characters.prefix(2))
        var session = ChatSession(title: "群聊", characterIds: cast.map(\.id), isGroupChat: true, chatMode: .group)
        session.ensureTreeAndStatesInitialized()
        XCTAssertTrue(session.sceneHeadcount().includesUser)
        let count = session.sceneHeadcount().total
        session.godMode = true
        XCTAssertEqual(session.sceneHeadcount().total, count - 1)
        let saved = try JSONEncoder().encode(session)
        let restored = try JSONDecoder().decode(ChatSession.self, from: saved)
        XCTAssertTrue(restored.observing)
        let scene = ChatMessage(role: .system, senderId: "scene", senderName: "场景事件",
            content: "窗外落下雨滴", visibleTo: [cast[0].id.uuidString])
        session.appendTreeMessage(scene)
        func prompt(_ card: CharacterCard, _ chat: ChatSession) -> String {
            ContextProjector.project(session: chat, targetCharacter: card, groupCharacters: cast,
                persona: UserPersona(name: "幕后身份765", description: "人设秘密456"),
                preset: ws.presets[0], lorebooks: [], regexScripts: [], globalVariables: [:])
                .messages.map(\.content).joined()
        }
        let observed = prompt(cast[0], session)
        XCTAssertTrue(observed.contains("窗外落下雨滴"))
        XCTAssertFalse(observed.contains("导演"))
        XCTAssertFalse(observed.contains("上帝模式"))
        XCTAssertFalse(observed.contains("幕后身份765"))
        XCTAssertFalse(observed.contains("人设秘密456"))
        XCTAssertFalse(prompt(cast[1], session).contains("窗外落下雨滴"))
        session.godMode = false
        XCTAssertEqual(session.sceneHeadcount().total, count)
        XCTAssertTrue(prompt(cast[0], session).contains("幕后身份765"))
        XCTAssertEqual(session.messages.count, 1)
    }

    func testDirectorContinuitySurvivesReloadAndFollowsFocusWithoutLeaking() throws {
        let ws = SampleDataFactory.makeInitialWorkspace()
        let cast = Array(ws.characters.prefix(2))
        let id = cast[0].id.uuidString
        var chat = ChatSession(title: "连续性", characterIds: cast.map(\.id), isGroupChat: true, chatMode: .group)
        chat.godMode = true
        chat.ensureTreeAndStatesInitialized()
        let start = ChatMessage(role: .system, senderName: "场景", content: "夜幕降临")
        chat.appendTreeMessage(start)
        let raw = #"{"scene_event":"电话无人接听。","character_facts":{"\#(id)":"仍被绑架，未获救，私密编号731"},"scene_changes":[{"char_id":"\#(id)","new_scene":"旧楼"}],"stop_turn":true}"#
        let first = try XCTUnwrap(DirectorEngine.parseSceneOrder(raw, instruction: "安排离场"))
        _ = DirectorEngine.commitScene(first, session: &chat, characters: cast)
        for _ in 0..<24 {
            chat.appendTreeMessage(ChatMessage(role: .system, senderId: "scene", senderName: "场景", content: "时间推移"))
        }
        chat = try JSONDecoder().decode(ChatSession.self, from: JSONEncoder().encode(chat))
        let context = DirectorEngine.buildEvaluationUserPrompt(session: chat, characters: cast,
            personaName: "场外", activeScene: chat.userCurrentScene, autoTurnSoFar: 0)
        XCTAssertTrue(context.contains("仍被绑架"))
        let focus = try XCTUnwrap(DirectorEngine.parseSceneOrder(
            #"{"scene_event":"楼板传来脚步声。","focus_character":"\#(id)","stop_turn":false}"#, instruction: "聚焦失踪者"))
        let speaker = DirectorEngine.commitScene(focus, session: &chat, characters: cast)
        XCTAssertEqual(speaker, cast[0].id)
        XCTAssertEqual(chat.userCurrentScene, "旧楼")
        XCTAssertEqual(chat.messages.last?.visibleTo.contains(cast[1].id.uuidString), false)
        let prompt = ContextProjector.project(session: chat, targetCharacter: cast[0], groupCharacters: cast,
            persona: ws.personas[0], preset: ws.presets[0], lorebooks: [], regexScripts: [], globalVariables: [:])
        XCTAssertFalse(prompt.messages.contains { $0.content.contains("私密编号731") })
        let export = try TavernFormatParser.exportChatJSONL(session: chat, characterName: "A", userName: "B")
        XCTAssertFalse(String(decoding: export, as: UTF8.self).contains("私密编号731"))
        let resolved = try XCTUnwrap(DirectorEngine.parseSceneOrder(
            #"{"scene_event":"门被推开。","character_facts":{"\#(id)":"已经获救"}}"#, instruction: "改变处境"))
        _ = DirectorEngine.commitScene(resolved, session: &chat, characters: cast)
        let current = DirectorEngine.continuity(branch: chat.activeBranchMessages(), characters: cast)
        XCTAssertTrue(current.contains("已经获救"))
        XCTAssertFalse(current.contains("仍被绑架"))
        chat.activeLeafMessageId = start.id
        XCTAssertEqual(DirectorEngine.continuity(branch: chat.activeBranchMessages(), characters: cast), "")
    }

    func testUpdateTemplateCannotCreateSecondPanelAfterDisplayPreparation() {
        let status = RegexScript(scriptName: "status", findRegex: "<StatusPlaceHolderImpl/>",
            replaceString: "<div>STATUS_OK</div>", placement: [.aiOutput], markdownOnly: true)
        for tag in ["update", "UpdateVariable"] {
            let progress = RegexScript(scriptName: "progress",
                findRegex: #"/<\#(tag)(?:variable)?>(?!.*<\/\#(tag)(?:variable)?>)\s*(.*)\s*$/gsi"#,
                replaceString: "<div class='night-sky-thinking'>$1</div>", placement: [.aiOutput], markdownOnly: true)
            let complete = RegexScript(scriptName: "complete",
                findRegex: #"/<\#(tag)(?:variable)?>\s*(.*)\s*<\/\#(tag)(?:variable)?>/gsi"#,
                replaceString: "<details class='night-sky-complete'><summary>展开思绪</summary>$1</details>",
                placement: [.aiOutput], markdownOnly: true)
            for suffix in ["", "</\(tag)>"] {
                let raw = "正文<\(tag)><Analysis>PRIVATE</Analysis><JSONPatch>[]</JSONPatch>" + suffix
                let message = ChatMessage(role: .assistant, senderName: "A", content: raw)
                var ctx = MacroContext(charName: "A", userName: "B")
                let rules = [progress, complete, status]
                let prepared = MVUEngine.prepareDisplayInput(for: message, scripts: rules)
                let rendered = RegexEngine.apply(rules, to: prepared, placement: .aiOutput, forPrompt: false, macroContext: &ctx)
                XCTAssertFalse(rendered.contains("night-sky"))
                let display = RegexEngine.storyDisplay(rendered)
                XCTAssertTrue(display.hasPrefix("正文"))
                XCTAssertFalse(display.contains("PRIVATE"))
                XCTAssertTrue(display.contains("STATUS_OK"))
                let explicit = RegexEngine.apply(rules, to: "<StatusPlaceHolderImpl/>" + raw, placement: .aiOutput, forPrompt: false, macroContext: &ctx)
                XCTAssertFalse(explicit.contains("night-sky"))
                XCTAssertTrue(explicit.contains("STATUS_OK"))
                let standalone = RegexEngine.apply([progress, complete], to: raw, placement: .aiOutput, forPrompt: false, macroContext: &ctx)
                XCTAssertTrue(standalone.contains("night-sky"))
                XCTAssertEqual(message.content, raw)
            }
        }
    }

    func testInlineThoughtPanelIsRemovedBeforeStatusRegex() {
        let widget = "<details><summary>🌕 月圆思成，思路清晰 <span>展开思绪</span></summary><div>思绪内容</div></details>"
        let message = ChatMessage(role: .assistant, senderName: "角色", content: "正文" + widget + "<update>数据</update>")
        let status = RegexScript(scriptName: "状态栏", findRegex: "StatusPlaceHolderImpl", replaceString: "<div>面板</div>", placement: [.aiOutput])
        let result = MVUEngine.prepareDisplayInput(for: message, scripts: [status])
        XCTAssertEqual(result, "正文<update>数据</update>\n<StatusPlaceHolderImpl/>")
        XCTAssertEqual(MVUEngine.prepareDisplayInput(for: message, scripts: []), message.content)
        XCTAssertEqual(MVUEngine.withoutThoughtPanels("<div>前文" + widget + "后文</div>"), "<div>前文后文</div>")
        let unrelated = "<details><summary>天气</summary>晴朗</details>"
        XCTAssertEqual(MVUEngine.withoutThoughtPanels(unrelated), unrelated)
    }

    func testDirectorMetadataDoesNotBecomeSceneContent() throws {
        let secret = "切换天气"
        for value in ["导 演的声音", "幕后安排", "The DIRECTOR intervenes", "系统指令", "切 换 天 气"] {
            let json = #"{"scene_event":"\#(value)"}"#
            XCTAssertNil(DirectorEngine.parseSceneOrder(json, instruction: secret))
        }
        let raw = #"{"scene_event":"天色暗下来。","scene_changes":[{"char_id":"a","new_scene":"导演控制室"}]}"#
        let order = try XCTUnwrap(DirectorEngine.parseSceneOrder(raw, instruction: secret))
        XCTAssertTrue(order.decision.sceneChanges.isEmpty)
    }

    func testDirectorOrderFiltering() throws {
        let secret = "暗号927安排暴雨"
        XCTAssertNil(DirectorEngine.parseSceneOrder(#"{"scene_event":"暗号927安排暴雨"}"#, instruction: secret))
        XCTAssertNil(DirectorEngine.parseSceneOrder(#"{"scene_event":"导演要求暴雨"}"#, instruction: secret))
        XCTAssertNil(DirectorEngine.parseSceneOrder("{}", instruction: secret))
        let response = #"{"scene_event":"雨点砸在窗上。","speaker_reason":"暗号927安排暴雨","scene_changes":[{"char_id":"user","new_scene":"门口"}],"visibility_overrides":["外人"]}"#
        let order = try XCTUnwrap(DirectorEngine.parseSceneOrder(response, instruction: secret))
        XCTAssertEqual(order.event, "雨点砸在窗上。")
        XCTAssertTrue(order.decision.speakerReason.isEmpty)
        XCTAssertTrue(order.decision.sceneChanges.isEmpty)
        XCTAssertTrue(order.decision.visibilityOverrides.isEmpty)
    }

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
    func testStoreRewindTriggersNonBlockingExternalCleanupHook() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let hook = MockRewindCleanupHook(shouldFail: true)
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

        // Await the dispatched task itself, not a separate timer racing a utility queue.
        let cleanup = try XCTUnwrap(store.latestRewindCleanup)
        await cleanup.value
        let calls = await hook.snapshotCalls()
        XCTAssertEqual(calls.count, 1)
        let call = try XCTUnwrap(calls.first)
        XCTAssertEqual(call.0, created.id)
        XCTAssertEqual(call.1, [m2.id])
        let current = try XCTUnwrap(store.workspace.sessions.first { $0.id == created.id })
        XCTAssertEqual(current.activeLeafMessageId, m1.id)
        XCTAssertFalse(current.messages.contains { $0.id == m2.id })
        let noOp = store.rewindToMessage(in: created.id, targetMessageId: m1.id, deleteTarget: false)
        XCTAssertTrue(noOp.deletedMessageIds.isEmpty)
        XCTAssertNil(store.latestRewindCleanup)
        await store.flushPendingChanges()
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

    func testCharacterCardImportRecognizesEmbeddedRegexLorebookAndDepthPrompt() throws {
        // SillyTavern / Tavo CCv2/CCv3 card with embedded character_book, extensions.regex_scripts, and extensions.depth_prompt
        let cardJSON = """
        {
          "spec": "chara_card_v3",
          "spec_version": "3.0",
          "data": {
            "name": "林知微",
            "description": "雾港古董钟表师",
            "first_mes": "你好，旅人。",
            "character_book": {
              "name": "林知微专属世界书",
              "entries": {
                "0": {
                  "keys": ["发条"],
                  "content": "黄铜发条是林知微家传信物。",
                  "enabled": true
                }
              }
            },
            "extensions": {
              "regex_scripts": [
                {
                  "scriptName": "隐藏状态标签",
                  "findRegex": "/\\\\[HP:\\\\d+\\\\]/g",
                  "replaceString": "",
                  "placement": [2],
                  "disabled": false,
                  "markdownOnly": true
                }
              ],
              "depth_prompt": {
                "prompt": "保持克制冷静的钟表师口吻。",
                "depth": 4,
                "role": "system"
              }
            }
          }
        }
        """

        let payload = try TavernFormatParser.parseFile(data: Data(cardJSON.utf8), fileName: "linzhiwei.json")
        guard case .character(let parsed) = payload else {
            XCTFail("Expected character payload")
            return
        }

        XCTAssertEqual(parsed.character.name, "林知微")
        XCTAssertNotNil(parsed.embeddedLorebook)
        XCTAssertEqual(parsed.embeddedLorebook?.entries.count, 1)
        XCTAssertFalse(parsed.embeddedLorebook?.isGlobalActive ?? true)
        XCTAssertEqual(parsed.embeddedRegexScripts.count, 1)
        XCTAssertEqual(parsed.embeddedRegexScripts[0].scriptName, "隐藏状态标签")
        XCTAssertEqual(parsed.embeddedRegexScripts[0].ownerCharacterId, parsed.character.id)
        XCTAssertEqual(parsed.character.embeddedRegexIds, [parsed.embeddedRegexScripts[0].id])
        XCTAssertEqual(parsed.character.depthPrompt, "保持克制冷静的钟表师口吻。")

        // Verify PNG export -> re-import preserves embedded lorebook, regex scripts, and depth prompt losslessly!
        let exportedPNG = try TavernFormatParser.exportCharacterPNG(
            parsed.character,
            avatarPNGData: nil,
            embeddedLorebook: parsed.embeddedLorebook,
            embeddedRegexScripts: parsed.embeddedRegexScripts
        )
        let reimportedPayload = try TavernFormatParser.parseFile(data: exportedPNG, fileName: "linzhiwei.png")
        guard case .character(let reimported) = reimportedPayload else {
            XCTFail("Expected reimported character payload")
            return
        }
        XCTAssertEqual(reimported.embeddedLorebook?.entries.count, 1)
        XCTAssertEqual(reimported.embeddedRegexScripts.count, 1)
        XCTAssertEqual(reimported.character.depthPrompt, "保持克制冷静的钟表师口吻。")
    }

    @MainActor
    func testGroupChatStrictlyIsolatesPerCharacterLorebooksAndRegexAndAutoBindsOnNewChat() {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let store = TavernStore(storage: StorageService(customRoot: tempDir))

        let aliceBook = Lorebook(
            name: "爱丽丝专属世界书",
            isGlobalActive: false,
            entries: [LorebookEntry(comment: "爱丽丝秘密", keys: ["暗号"], content: "爱丽丝专属情报：红蔷薇。", isConstant: true)]
        )
        let bobBook = Lorebook(
            name: "鲍勃专属世界书",
            isGlobalActive: false,
            entries: [LorebookEntry(comment: "鲍勃秘密", keys: ["暗号"], content: "鲍勃专属情报：蓝锚链。", isConstant: true)]
        )
        let sharedBook = Lorebook(
            name: "全局公共世界书",
            isGlobalActive: true,
            entries: [LorebookEntry(comment: "公共设定", keys: [], content: "公共世界观：雾港常年多雨。", isConstant: true)]
        )

        var alice = CharacterCard(name: "爱丽丝", description: "侦探", embeddedLorebookId: aliceBook.id, boundLorebookIds: [aliceBook.id])
        var bob = CharacterCard(name: "鲍勃", description: "水手", embeddedLorebookId: bobBook.id, boundLorebookIds: [bobBook.id])

        let aliceRegex = RegexScript(
            scriptName: "爱丽丝专属替换",
            findRegex: "ALICE_TAG",
            replaceString: "ALICE_REPLACED",
            placement: [.aiOutput],
            ownerCharacterId: alice.id
        )
        let bobRegex = RegexScript(
            scriptName: "鲍勃专属替换",
            findRegex: "BOB_TAG",
            replaceString: "BOB_REPLACED",
            placement: [.aiOutput],
            ownerCharacterId: bob.id
        )
        alice.embeddedRegexIds = [aliceRegex.id]
        bob.embeddedRegexIds = [bobRegex.id]

        store.workspace.lorebooks = [aliceBook, bobBook, sharedBook]
        store.workspace.regexScripts = [aliceRegex, bobRegex]
        store.workspace.characters = [alice, bob]

        // 1. Single chat auto-binds Alice's lorebook & regex with ZERO manual picking!
        let singleSession = store.createSession(for: alice)
        let singleLores = store.activeLorebooks(for: singleSession, speakerCharacterId: alice.id)
        let singleRegexes = store.activeRegexScripts(for: singleSession, speakerCharacterId: alice.id)
        XCTAssertTrue(singleLores.contains(where: { $0.id == aliceBook.id }))
        XCTAssertFalse(singleLores.contains(where: { $0.id == bobBook.id }))
        XCTAssertEqual(singleRegexes.map(\.id), [aliceRegex.id])

        // 2. Group chat auto-binds AND strictly isolates Alice vs Bob!
        let groupSession = store.createGroupSession(title: "隔离测试群", characters: [alice, bob])
        let aliceLores = store.activeLorebooks(for: groupSession, speakerCharacterId: alice.id)
        let bobLores = store.activeLorebooks(for: groupSession, speakerCharacterId: bob.id)

        XCTAssertTrue(aliceLores.contains(where: { $0.id == aliceBook.id }))
        XCTAssertTrue(aliceLores.contains(where: { $0.id == sharedBook.id }))
        XCTAssertFalse(aliceLores.contains(where: { $0.id == bobBook.id }))

        XCTAssertTrue(bobLores.contains(where: { $0.id == bobBook.id }))
        XCTAssertTrue(bobLores.contains(where: { $0.id == sharedBook.id }))
        XCTAssertFalse(bobLores.contains(where: { $0.id == aliceBook.id }))

        let aliceRegexes = store.activeRegexScripts(for: groupSession, speakerCharacterId: alice.id)
        let bobRegexes = store.activeRegexScripts(for: groupSession, speakerCharacterId: bob.id)
        XCTAssertEqual(aliceRegexes.map(\.id), [aliceRegex.id])
        XCTAssertEqual(bobRegexes.map(\.id), [bobRegex.id])
    }

    func testSingleAndGroupChatEnforceSubjectiveActorLockAgainstGodView() {
        let ws = SampleDataFactory.makeInitialWorkspace()
        let alice = ws.characters[0]
        let bob = ws.characters[1]
        let persona = ws.personas[0]
        let preset = ws.presets[0]

        // Single chat check
        var singleSession = ChatSession(title: "单聊防上帝视角", characterIds: [alice.id], isGroupChat: false, chatMode: .single)
        singleSession.appendTreeMessage(ChatMessage(role: .user, senderName: persona.name, content: "你好！"))
        let singleProj = ContextProjector.project(
            session: singleSession,
            targetCharacter: alice,
            groupCharacters: [alice],
            persona: persona,
            preset: preset,
            lorebooks: [],
            regexScripts: [],
            globalVariables: [:]
        )
        XCTAssertTrue(singleProj.messages.first?.content.hasPrefix("【强制角色身份锁定 · 严禁上帝视角】") == true)
        XCTAssertTrue(singleProj.messages.last?.content.contains("轮到你（\(alice.displayName)）本人回应") == true)

        // Group chat check: self is excluded from "此刻在你眼前同处一室的人" & actor cue is at the very end
        var groupSession = ChatSession(title: "群聊防上帝视角", characterIds: [alice.id, bob.id], isGroupChat: true, chatMode: .group)
        groupSession.appendTreeMessage(ChatMessage(
            role: .user,
            senderName: persona.name,
            content: "大家好！",
            visibleTo: ["user", alice.id.uuidString, bob.id.uuidString]
        ))
        let groupProj = ContextProjector.project(
            session: groupSession,
            targetCharacter: alice,
            groupCharacters: [alice, bob],
            persona: persona,
            preset: preset,
            lorebooks: [],
            regexScripts: [],
            globalVariables: [:]
        )
        let sysText = groupProj.messages.first?.content ?? ""
        let tailText = groupProj.messages.last?.content ?? ""
        XCTAssertTrue(sysText.contains("强制角色身份锁定"))
        XCTAssertTrue(sysText.contains("只依据亲身经历"))
        XCTAssertFalse(groupProj.messages.contains { $0.content.contains("导演") })
        XCTAssertTrue(tailText.contains("此刻在你眼前同处一室的人：\(persona.name)、\(bob.displayName)"))
        XCTAssertTrue(tailText.hasSuffix("不要输出名字前缀。]"))
    }

    func testRegexEngineSafelyReplacesStatusPlaceholderWithHTMLAndJSWithoutCorruptingDollarSigns() {
        let statusRegex = RegexScript(
            scriptName: "状态栏美化",
            findRegex: "/(.*)<StatusPlaceHolderImpl\\/>/s",
            replaceString: "$1\n<div class=\"bar\"><script>const v = `${name}`; console.log('\\n' + v);</script>状态：雨夜</div>",
            placement: [.aiOutput],
            markdownOnly: true,
            minDepth: 0,
            maxDepth: 2
        )
        var ctx = MacroContext(charName: "毛利兰", userName: "用户")
        let greeting = "她站在雨中的站台。\n<StatusPlaceHolderImpl/>"

        // At depth 0 (within 0...2), status placeholder MUST be transformed cleanly & JS `${name}` / `\n` preserved verbatim!
        let rendered = RegexEngine.apply([statusRegex], to: greeting, placement: .aiOutput, forPrompt: false, macroContext: &ctx, messageDepth: 0)
        XCTAssertFalse(rendered.contains("<StatusPlaceHolderImpl/>"))
        XCTAssertTrue(rendered.contains("她站在雨中的站台。"))
        XCTAssertTrue(rendered.contains("const v = `${name}`;"))
        XCTAssertTrue(rendered.contains("console.log('\\n' + v);"))
        XCTAssertTrue(AutoContinueMerger.requiresRichHTMLRendering(rendered))

        // At depth 5 (outside maxDepth: 2), regex must NOT fire
        let deepRendered = RegexEngine.apply([statusRegex], to: greeting, placement: .aiOutput, forPrompt: false, macroContext: &ctx, messageDepth: 5)
        XCTAssertTrue(deepRendered.contains("<StatusPlaceHolderImpl/>"))
    }

    @MainActor
    func testLiveDisplayRegexRendersOpeningGreetingWithoutMutatingRawMessage() {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let store = TavernStore(storage: StorageService(customRoot: tempDir))

        var ran = CharacterCard(name: "毛利兰", firstMessage: "雨越下越大了。\n<StatusPlaceHolderImpl/>")
        let regex = RegexScript(
            scriptName: "状态栏替换",
            findRegex: "<StatusPlaceHolderImpl/>",
            replaceString: "<div class=\"status\">好感度 50</div>",
            placement: [.aiOutput],
            markdownOnly: true,
            ownerCharacterId: ran.id
        )
        ran.embeddedRegexIds = [regex.id]
        store.workspace.characters = [ran]
        store.workspace.regexScripts = [regex]

        let session = store.createSession(for: ran)
        guard let greetingMsg = session.activeBranchMessages().first else {
            XCTFail("Expected opening greeting")
            return
        }
        // Raw message keeps original placeholder non-destructively
        XCTAssertTrue(greetingMsg.content.contains("<StatusPlaceHolderImpl/>"))
        // Live display rendering transforms it into HTML card immediately!
        let displayed = store.renderedDisplayContent(for: greetingMsg, in: session, depthFromBottom: 0)
        XCTAssertFalse(displayed.contains("<StatusPlaceHolderImpl/>"))
        XCTAssertTrue(displayed.contains("<div class=\"status\">好感度 50</div>"))
    }

    @MainActor
    func testForceRescanSmartUpdatesExistingCharacterCardWithoutDuplicating() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let storage = StorageService(customRoot: tempDir)
        let store = TavernStore(storage: storage)

        // Simulate an older v2.0.0 character imported WITHOUT embedded regex/lorebook yet
        let oldRan = CharacterCard(name: "毛利兰", description: "空手道部主将", firstMessage: "你好<StatusPlaceHolderImpl/>")
        store.workspace.characters = [oldRan]
        store.workspace.lorebooks = []
        store.workspace.regexScripts = []

        // Drop full card with embedded lorebook + embedded regex into dedicated folder
        let fullCardJSON = """
        {
          "spec": "chara_card_v3",
          "data": {
            "name": "毛利兰",
            "description": "空手道部主将",
            "first_mes": "你好<StatusPlaceHolderImpl/>",
            "character_book": {
              "name": "毛利兰世界书",
              "entries": { "0": { "keys": ["帝丹"], "content": "帝丹高中", "enabled": true } }
            },
            "extensions": {
              "regex_scripts": [
                {
                  "scriptName": "毛利兰状态栏",
                  "findRegex": "<StatusPlaceHolderImpl/>",
                  "replaceString": "<div>状态栏</div>",
                  "placement": [2],
                  "markdownOnly": true
                }
              ]
            }
          }
        }
        """
        let dropFile = storage.subfolderURL(.characters).appendingPathComponent("ran.json")
        try Data(fullCardJSON.utf8).write(to: dropFile)

        // Mark fingerprint as already scanned once, then force-rescan!
        let candidates = storage.listDropFolderCandidates()
        store.workspace.importedFolderFingerprints = candidates.map(\.fingerprint)

        let skippedRun = store.scanDedicatedFolders(forceRescan: false)
        XCTAssertEqual(skippedRun.skipped, 1)
        XCTAssertEqual(store.workspace.characters.count, 1)
        XCTAssertTrue(store.workspace.regexScripts.isEmpty)

        let rescanRun = store.scanDedicatedFolders(forceRescan: true)
        XCTAssertEqual(rescanRun.imported, 1)
        // Must NOT duplicate character; must enrich existing character in-place!
        XCTAssertEqual(store.workspace.characters.count, 1)
        XCTAssertEqual(store.workspace.characters[0].id, oldRan.id)
        XCTAssertNotNil(store.workspace.characters[0].embeddedLorebookId)
        XCTAssertEqual(store.regexScripts(ownedBy: oldRan.id).count, 1)
    }

    func testDirectorPreHTMLAnalysisFiltersUserInputAndHidesHTMLFromStoryContext() {
        let rawDirectorJSON = """
        {
          "should_trigger_html": true,
          "html_task": "根据当前雨夜车站画一个复古怀表表盘显示23:10",
          "cleaned_story_input": "我低头看了眼手表，撑着伞向她走去，轻声问她还在等谁。",
          "is_pure_html_request": false
        }
        """
        let analysis = DirectorEngine.parseHTMLInputAnalysis(
            from: rawDirectorJSON,
            fallbackOriginalInput: "我低头看了眼手表，用html画个复古表盘，撑着伞向她走去，轻声问她还在等谁。"
        )
        XCTAssertNotNil(analysis)
        XCTAssertTrue(analysis?.shouldTriggerHTML == true)
        XCTAssertFalse(analysis?.isPureHTMLRequest == true)
        XCTAssertEqual(analysis?.cleanedStoryInput, "我低头看了眼手表，撑着伞向她走去，轻声问她还在等谁。")

        // Verify local fallback strips explicit HTML clauses cleanly
        let localClean = DirectorEngine.sanitizeHTMLInstructionsLocally("我走进酒馆，请用html给我画一个菜单，然后问她推荐哪杯酒。")
        XCTAssertFalse(localClean.localizedCaseInsensitiveContains("html"))
        XCTAssertTrue(localClean.contains("我走进酒馆"))
        XCTAssertTrue(localClean.contains("推荐哪杯酒"))

        // Verify ContextProjector uses `promptContentOverride` so the story model NEVER sees HTML instructions while UI keeps original content
        let ws = SampleDataFactory.makeInitialWorkspace()
        let userMsg = ChatMessage(
            role: .user,
            senderName: ws.personas[0].name,
            content: "我走进酒馆，用html画个酒单，问她推荐什么。",
            stateDigest: "酒单：琥珀蜂蜜酒、烟熏雪松",
            promptContentOverride: "我走进酒馆，问她推荐什么。"
        )
        let session = ChatSession(title: "前置净化测试", characterIds: [ws.characters[0].id], messages: [userMsg])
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
        let sentText = proj.messages.map(\.content).joined(separator: "\n")
        XCTAssertFalse(sentText.contains("用html画个酒单"))
        XCTAssertTrue(sentText.contains("我走进酒馆，问她推荐什么。"))
        XCTAssertTrue(sentText.contains("酒单：琥珀蜂蜜酒、烟熏雪松"))
        // Original UI content remains completely untouched!
        XCTAssertEqual(userMsg.content, "我走进酒馆，用html画个酒单，问她推荐什么。")
    }

    func testCardReloadDependenciesAndSingleBridge() {
        XCTAssertFalse(RichMessageWebView.dependsOnLastFloor("<details>状态</details>"))
        XCTAssertTrue(RichMessageWebView.dependsOnLastFloor("<script>getLastMessageId()</script>"))
        XCTAssertTrue(RichMessageWebView.dependsOnLastFloor("<script src='card.js'></script>"))
        let page = RichMessageWebView.buildHTMLDocument(rawContent: "文本", textHex: "#eee",
            accentHex: "#ccc", fontSize: 16, lineSpacing: 4, customCSS: "")
        XCTAssertEqual(page.components(separatedBy: "function initPrivateDomainTavernBridge").count, 2)
        XCTAssertTrue(page.contains("h === lastReportedHeight"))
    }

    func testStreamingPlainAndTaggedTextAgree() {
        let text = String(repeating: "雨声渐远。", count: 10000)
        let plain = RegexEngine.extractThinking(from: text, externalReasoning: "推演")
        XCTAssertEqual(plain.visibleContent, text)
        XCTAssertEqual(plain.thinking, "推演")
        let tagged = RegexEngine.extractThinking(from: "<think>推演</think>" + text)
        XCTAssertEqual(tagged.visibleContent, plain.visibleContent)
        XCTAssertEqual(tagged.thinking, plain.thinking)
        XCTAssertEqual(RegexEngine.storyDisplay(text + "<update>隐藏"), text)
    }

    func testRichMessageWebViewIncludesRecursiveExpansionAndTavernBridge() {
        let htmlDoc = RichMessageWebView.buildHTMLDocument(
            rawContent: "<div><style>.x{color:gold;}</style><script>const v = getVariables();</script><span>OK</span></div>",
            textHex: "#ECEAE4",
            accentHex: "#D9B073",
            fontSize: 15.5,
            lineSpacing: 6,
            customCSS: "",
            chatVariables: ["affection": "72", "money": "5000"]
        )
        XCTAssertTrue(htmlDoc.contains("for (let pass = 0; pass < 12; pass++)"))
        XCTAssertTrue(htmlDoc.contains("window.TavernHelper"))
        XCTAssertTrue(htmlDoc.contains("window.getVariables"))
        XCTAssertTrue(htmlDoc.contains("\"affection\""))
        XCTAssertTrue(htmlDoc.contains("\"5000\""))
    }

    func testSiblingIdMapByParentMatchesSiblingBranches() {
        var session = ChatSession(title: "树映射测试", characterIds: [])
        let root = ChatMessage(role: .user, senderName: "U", content: "R")
        session.appendTreeMessage(root)
        let b1 = ChatMessage(role: .assistant, senderName: "A", content: "B1")
        session.appendTreeMessage(b1, explicitParentId: root.id)
        let b2 = ChatMessage(role: .assistant, senderName: "A", content: "B2")
        session.appendTreeMessage(b2, explicitParentId: root.id)

        let map = session.siblingIdMapByParent()
        XCTAssertEqual(map[root.id], session.siblingBranches(of: b1.id).map(\.id))
        XCTAssertEqual(map[root.id]?.count, 2)
    }

    func testNarrativePOVFirstPersonOverridesThirdPersonPresetAndEscapedNewlines() {
        let ws = SampleDataFactory.makeInitialWorkspace()
        let alice = ws.characters[0]
        let bob = ws.characters[1]
        let persona = ws.personas[0]
        let preset = ws.presets[0]

        // Default POV MUST be .firstPerson ("我 / 你") in both Single & Group chat
        var single = ChatSession(title: "第一人称单聊", characterIds: [alice.id], isGroupChat: false, chatMode: .single)
        XCTAssertEqual(single.narrativePOV, .firstPerson)
        single.appendTreeMessage(ChatMessage(role: .user, senderName: persona.name, content: "你好"))

        let singleProj = ContextProjector.project(
            session: single,
            targetCharacter: alice,
            groupCharacters: [alice],
            persona: persona,
            preset: preset,
            lorebooks: [],
            regexScripts: [],
            globalVariables: [:]
        )
        XCTAssertTrue(singleProj.messages.first?.content.contains("第一人称强制铁律") == true)
        XCTAssertTrue(singleProj.messages.last?.content.contains("【强制第一人称】") == true)

        // Switching to .thirdPersonLimited removes the first-person override cleanly
        single.narrativePOV = .thirdPersonLimited
        let thirdProj = ContextProjector.project(
            session: single,
            targetCharacter: alice,
            groupCharacters: [alice],
            persona: persona,
            preset: preset,
            lorebooks: [],
            regexScripts: [],
            globalVariables: [:]
        )
        XCTAssertTrue(thirdProj.messages.first?.content.contains("第三人称限知") == true)
        XCTAssertFalse(thirdProj.messages.last?.content.contains("【强制第一人称】") == true)

        // Group chat first-person distinguishes self ("我") from other group members
        var group = ChatSession(title: "第一人称群聊", characterIds: [alice.id, bob.id], isGroupChat: true, chatMode: .group)
        group.appendTreeMessage(ChatMessage(role: .user, senderName: persona.name, content: "走吧", visibleTo: ["user", alice.id.uuidString, bob.id.uuidString]))
        let groupProj = ContextProjector.project(
            session: group,
            targetCharacter: alice,
            groupCharacters: [alice, bob],
            persona: persona,
            preset: preset,
            lorebooks: [],
            regexScripts: [],
            globalVariables: [:]
        )
        XCTAssertTrue(groupProj.messages.first?.content.contains("唯独描写你自己") == true)
        XCTAssertTrue(groupProj.messages.last?.content.contains("【强制第一人称】") == true)

        // Non-script regex with double-escaped \n renders real newlines
        let mdRegex = RegexScript(scriptName: "状态栏换行", findRegex: "\\[BAR\\]", replaceString: "\\n### 状态\\n正常", placement: [.aiOutput], markdownOnly: true)
        var ctx = MacroContext(charName: alice.displayName, userName: persona.name)
        let out = RegexEngine.apply([mdRegex], to: "正文[BAR]", placement: .aiOutput, forPrompt: false, macroContext: &ctx)
        XCTAssertFalse(out.contains("\\n"))
        XCTAssertTrue(out.contains("\n### 状态\n正常"))
    }

    func testDirectorPromptIncludesCharacterTraitDigestsAndParsesSpeakerReason() {
        let jiang = CharacterCard(
            name: "姜来",
            description: "头顶有一根随情绪晃动的呆毛，水蓝色大眼睛，穿浅蓝针织毛衣。",
            personality: "容易害羞、内心戏丰富",
            tags: ["呆毛", "邻家少女"]
        )
        let xing = CharacterCard(
            name: "星澜",
            description: "湖绿色眼睛，常戴带青蓝灯带的头戴式耳机，气场冷冽。",
            personality: "占有欲强、毒舌",
            tags: ["耳机", "高冷"]
        )
        var session = ChatSession(title: "特征匹配测试", characterIds: [jiang.id, xing.id], isGroupChat: true, chatMode: .group)
        session.appendTreeMessage(ChatMessage(
            role: .user,
            senderName: "旅人",
            content: "我笑着看向那个戴着青蓝灯带耳机的女生。",
            visibleTo: ["user", jiang.id.uuidString, xing.id.uuidString]
        ))

        let prompt = DirectorEngine.buildEvaluationUserPrompt(
            session: session,
            characters: [jiang, xing],
            personaName: "旅人",
            activeScene: "default",
            autoTurnSoFar: 0,
            triggeredByUser: true
        )
        XCTAssertTrue(prompt.contains("特征档案="))
        XCTAssertTrue(prompt.contains("青蓝灯带"))
        XCTAssertTrue(prompt.contains("呆毛"))
        XCTAssertTrue(prompt.contains("玩家「旅人」刚刚发出最新消息"))

        let json = """
        {
          "status_changes": [],
          "scene_changes": [],
          "visibility_overrides": [],
          "speaker_reason": "玩家提到青蓝灯带耳机，精准匹配星澜的外貌特征",
          "suggested_next_speaker": "\(xing.id.uuidString)",
          "stop_turn": false
        }
        """
        let decision = DirectorEngine.parseDecision(from: json)
        XCTAssertEqual(decision?.suggestedNextSpeaker, xing.id.uuidString)
        XCTAssertTrue(decision?.speakerReason.contains("青蓝灯带耳机") == true)
    }

    func testWebViewHeightCacheAndRealisticInitialEstimatePreventCollapseJump() {
        let key = "test-height-\(UUID().uuidString)"
        XCTAssertNil(WebViewHeightCache.shared.height(forKey: key))
        WebViewHeightCache.shared.setHeight(642.0, forKey: key)
        XCTAssertEqual(WebViewHeightCache.shared.height(forKey: key), 642.0)

        let richReply = String(repeating: "这是一段较长的角色回复内容，用来验证切换 WebView 时不会塌缩到 44pt。\n", count: 10) + "<style>.card{color:gold;}</style><div>状态栏</div>"
        let est = WebViewHeightCache.estimatedInitialHeight(for: richReply, fontSize: 15.5, lineSpacing: 6)
        XCTAssertGreaterThan(est, 350)
    }

    @MainActor
    func testLateJoiningCharacterCannotSeeEarlierMessagesOrGlobalMemorySummary() {
        let store = TavernStore()
        let alice = CharacterCard(name: "姜来", firstMessage: "这是只对姜来说的开场秘密。")
        let lateJoiner = CharacterCard(name: "星澜", firstMessage: "星澜开场。")
        store.workspace.characters.append(contentsOf: [alice, lateJoiner])

        var session = store.createSession(for: alice)
        // Simulate legacy message with empty visibleTo + earlier secret conversation + global memory summary
        session.appendTreeMessage(ChatMessage(
            role: .user,
            senderName: "旅人",
            content: "旧暗号：紫罗兰999（只有姜来听得见）。",
            visibleTo: []
        ))
        let secretReply = ChatMessage(
            role: .assistant,
            senderId: alice.id.uuidString,
            senderName: alice.displayName,
            speakerCharacterId: alice.id,
            content: "好，我记住紫罗兰999了。",
            visibleTo: ["user", alice.id.uuidString]
        )
        session.appendTreeMessage(secretReply)
        session.longMemoryEnabled = true
        session.recordMemorySummary("【长记忆秘密】旅人和姜来约定了暗号紫罗兰999。", sourceMsgId: secretReply.id)

        if let sIdx = store.workspace.sessions.firstIndex(where: { $0.id == session.id }) {
            store.workspace.sessions[sIdx] = session
        }

        // Now invite lateJoiner mid-conversation!
        store.addCharacterToSession(sessionId: session.id, character: lateJoiner)
        guard var updated = store.workspace.sessions.first(where: { $0.id == session.id }) else {
            return XCTFail("Session should exist")
        }

        // All pre-join messages MUST physically exclude lateJoiner (even the legacy empty-visibleTo one!)
        for msg in updated.messages {
            XCTAssertFalse(msg.visibleTo.contains(lateJoiner.id.uuidString), "Pre-join message leaked to lateJoiner!")
            XCTAssertFalse(msg.visibleTo.isEmpty, "Pre-join empty visibleTo must be frozen before join")
        }

        // Now send a post-join message in the current scene
        let afterJoinMsg = ChatMessage(
            role: .user,
            senderName: "旅人",
            content: "星澜，你刚到呀，欢迎！",
            visibleTo: updated.visibleParticipantIds(inScene: updated.userCurrentScene)
        )
        updated.appendTreeMessage(afterJoinMsg)

        let persona = UserPersona(name: "旅人")
        let preset = SampleDataFactory.makeInitialWorkspace().presets[0]
        let projectedForLateJoiner = ContextProjector.project(
            session: updated,
            targetCharacter: lateJoiner,
            groupCharacters: [alice, lateJoiner],
            persona: persona,
            preset: preset,
            lorebooks: [],
            regexScripts: [],
            globalVariables: [:]
        )
        let joinedLateText = projectedForLateJoiner.messages.map(\.content).joined(separator: "\n")
        XCTAssertFalse(joinedLateText.contains("紫罗兰999"), "Late joiner MUST NOT see pre-join messages OR global memorySummary!")
        XCTAssertTrue(joinedLateText.contains("星澜，你刚到呀，欢迎！"), "Late joiner MUST see messages after joining")
        XCTAssertTrue(joinedLateText.contains("共 3 人在场"), "Scene brief must lock exact headcount (星澜 + 姜来 + 旅人 = 3)")
        XCTAssertTrue(joinedLateText.contains("严格入场信息隔离"), "Late joiner must receive explicit late-entry isolation instruction")

        // Meanwhile Alice (who witnessed everything) STILL receives the full history and memorySummary
        let projectedForAlice = ContextProjector.project(
            session: updated,
            targetCharacter: alice,
            groupCharacters: [alice, lateJoiner],
            persona: persona,
            preset: preset,
            lorebooks: [],
            regexScripts: [],
            globalVariables: [:]
        )
        let joinedAliceText = projectedForAlice.messages.map(\.content).joined(separator: "\n")
        XCTAssertTrue(joinedAliceText.contains("紫罗兰999"))
        XCTAssertTrue(joinedAliceText.contains("【长记忆秘密】"))
    }

    @MainActor
    func testDirectorSceneChangesRecomputeVisibilityAndTrackExactSceneHeadcount() {
        let store = TavernStore()
        let alice = CharacterCard(name: "姜来", firstMessage: "姜来开场白。")
        let bob = CharacterCard(name: "星澜", firstMessage: "星澜开场白。")
        store.workspace.characters.append(contentsOf: [alice, bob])

        // Start group chat with ONLY Alice present and Bob off-stage
        var session = store.createGroupSession(
            title: "场景人数测试",
            characters: [alice, bob],
            initiallyPresentCharacterIds: [alice.id]
        )

        let initialCount = session.sceneHeadcount()
        XCTAssertEqual(initialCount.characters, 1)
        XCTAssertTrue(initialCount.includesUser)
        XCTAssertEqual(initialCount.total, 2)
        // Opening greeting must NOT be visible to off-stage Bob
        XCTAssertEqual(session.messages.count, 1)
        XCTAssertFalse(session.messages[0].visibleTo.contains(bob.id.uuidString))

        // Turn 1: User speaks while Bob is off-stage -> Bob must NOT see Turn 1
        let turn1 = ChatMessage(
            role: .user,
            senderName: "旅人",
            sceneId: "default",
            content: "姜来，先别告诉星澜这件事。",
            visibleTo: session.visibleParticipantIds(inScene: "default")
        )
        session.appendTreeMessage(turn1)
        XCTAssertFalse(turn1.visibleTo.contains(bob.id.uuidString))

        // Director prompt clearly separates present vs absent roster with exact headcount
        let dirPrompt = DirectorEngine.buildEvaluationUserPrompt(
            session: session,
            characters: [alice, bob],
            personaName: "旅人",
            activeScene: "default",
            autoTurnSoFar: 0,
            triggeredByUser: true
        )
        XCTAssertTrue(dirPrompt.contains("共 2 人（1 位存活角色"))
        XCTAssertTrue(dirPrompt.contains("【当前不在场角色（共 1 位"))

        // Turn 2: User announces Bob just walked in; Director moves Bob to "default" -> Turn 2 becomes visible to Bob, Turn 1 stays hidden!
        let turn2 = ChatMessage(
            role: .user,
            senderName: "旅人",
            sceneId: "default",
            content: "这时星澜推门走进了房间。",
            visibleTo: session.visibleParticipantIds(inScene: "default")
        )
        session.appendTreeMessage(turn2)

        let decision = DirectorDecision(
            sceneChanges: [DirectorSceneChange(charId: bob.id.uuidString, newScene: "default", reason: "星澜推门进入")],
            suggestedNextSpeaker: bob.id.uuidString,
            stopTurn: false
        )
        let nextSpeaker = GroupTurnGuard.applyDecision(
            decision,
            to: &session,
            settledMessageId: turn2.id,
            characters: [alice, bob],
            activeScene: "default"
        )
        XCTAssertEqual(nextSpeaker, bob.id)
        XCTAssertEqual(session.sceneHeadcount().total, 3)

        let storedTurn1 = session.messages.first(where: { $0.id == turn1.id })!
        let storedTurn2 = session.messages.first(where: { $0.id == turn2.id })!
        XCTAssertFalse(storedTurn1.visibleTo.contains(bob.id.uuidString), "Turn 1 BEFORE Bob arrived must remain physically hidden")
        XCTAssertTrue(storedTurn2.visibleTo.contains(bob.id.uuidString), "Turn 2 when Bob arrived must become visible to Bob")

        // Rewinding back to Turn 1 must put Bob back off-stage!
        _ = session.rewindToMessage(targetMessageId: turn1.id, deleteTarget: false)
        XCTAssertEqual(session.characterState(for: bob.id).currentScene, ChatSession.offStageSceneId)
        XCTAssertEqual(session.sceneHeadcount().total, 2)
    }

    func testMVUInitVarUpdateVariableStatusPlaceholderAutoAppendAndNoHTMLDuplication() {
        // 1. Extract [InitVar] from a disabled lorebook entry (standard SillyTavern/Tavo MVU pattern)
        let initEntry = LorebookEntry(
            comment: "[InitVar] 初始变量",
            keys: ["[InitVar]"],
            content: """
            ```json
            {
              "日期": ["9月15日", "当前日期"],
              "时间": "16:00",
              "地点": "林荫道",
              "姜来": {
                "好感度": [10, "对玩家的好感度"]
              }
            }
            ```
            """,
            isEnabled: false
        )
        let book = Lorebook(name: "姜来 · 专属世界书", entries: [initEntry])
        guard let initial = MVUEngine.extractInitialStatData(from: [book]) else {
            return XCTFail("Should extract [InitVar] even from disabled lorebook entry")
        }
        XCTAssertEqual(MVUEngine.resolvePath("日期", in: initial), "9月15日")
        XCTAssertEqual(MVUEngine.resolvePath("姜来.好感度", in: initial), "10")

        // 2. Execute <UpdateVariable> block (3-arg _.set old->new, 2-arg _.set, and _.add preserving [val, desc] tuples)
        let aiReply = """
        我轻轻点点头，把伞往你这边倾了倾。
        <UpdateVariable>
        <Analysis>玩家态度友善，好感度+15，地点转移到校门口。</Analysis>
        _.set('时间', '16:00', '16:15'); // 时间推进
        _.set('地点', '校门口');
        _.add('姜来.好感度', 15);
        </UpdateVariable>
        """
        let applied = MVUEngine.applyUpdateVariables(from: aiReply, into: initial)
        XCTAssertTrue(applied.changed)
        XCTAssertEqual(MVUEngine.resolvePath("时间", in: applied.updated), "16:15")
        XCTAssertEqual(MVUEngine.resolvePath("地点", in: applied.updated), "校门口")
        XCTAssertEqual(MVUEngine.resolvePath("姜来.好感度", in: applied.updated), "25")

        // 3. MacroEngine resolves {{get_message_variable::...}} from stat_data
        let serialized = MVUEngine.serializeStatData(applied.updated) ?? ""
        var macroCtx = MacroContext(charName: "姜来", userName: "旅人", chatVariables: ["stat_data": serialized])
        XCTAssertEqual(MacroEngine.render("{{get_message_variable::stat_data.地点}}", context: &macroCtx), "校门口")

        // 4. Turn #2 AI reply without raw <StatusPlaceHolderImpl/> gets auto-appended for display rendering (never duplicated!)
        let statusRegex = RegexScript(
            scriptName: "状态栏美化",
            findRegex: "/(.*)<StatusPlaceHolderImpl\\/>/s",
            replaceString: "$1<div class='status'>OK</div>",
            placement: [.aiOutput],
            markdownOnly: true
        )
        let turn2Msg = ChatMessage(role: .assistant, senderName: "姜来", content: aiReply)
        let prepared = MVUEngine.prepareDisplayInput(for: turn2Msg, scripts: [statusRegex])
        XCTAssertTrue(prepared.contains("<StatusPlaceHolderImpl/>"))
        let renderedTurn2 = RegexEngine.apply([statusRegex], to: prepared, placement: .aiOutput, forPrompt: false, macroContext: &macroCtx)
        XCTAssertTrue(renderedTurn2.contains("<div class='status'>OK</div>"))

        // Opening greeting that ALREADY contains <StatusPlaceHolderImpl/> must NOT get a second copy
        let greetingMsg = ChatMessage(role: .assistant, senderName: "姜来", content: "开场白\n<StatusPlaceHolderImpl/>")
        let preparedGreeting = MVUEngine.prepareDisplayInput(for: greetingMsg, scripts: [statusRegex])
        XCTAssertEqual(preparedGreeting.components(separatedBy: "<StatusPlaceHolderImpl/>").count - 1, 1)

        // 5. Dedicated objective HTML gate does NOT duplicate character status bars
        XCTAssertFalse(AutoContinueMerger.shouldTriggerObjectiveVisualScene("更新状态栏与好感度"))
    }

    func testMVUJsonPatchAfterUpdateAnalysisAndYAMLWithEmptyBraces() {
        // YAML [InitVar] containing an inline `{}` empty object MUST NOT short-circuit YAML parsing!
        let yamlInit = LorebookEntry(
            comment: "[InitVar]",
            content: """
            日期: "9月15日"
            时间: "16:00"
            天气: "晴"
            地点: "林荫道"
            物品: {}
            姜来:
              好感度: 0
              念念说: "他会相信我吗"
            """,
            isEnabled: false
        )
        let book = Lorebook(name: "姜来世界书", entries: [yamlInit])
        guard let initStat = MVUEngine.extractInitialStatData(from: [book]) else {
            return XCTFail("YAML [InitVar] with inline {} must parse cleanly")
        }
        XCTAssertEqual(MVUEngine.resolvePath("日期", in: initStat), "9月15日")
        XCTAssertEqual(MVUEngine.resolvePath("姜来.念念说", in: initStat), "他会相信我吗")

        // <UpdateVariable> containing <update_analysis> CoT followed by fenced JSON Patch must apply cleanly
        let replyWithJsonPatch = """
        我眨了眨眼，抬起头看你。
        <UpdateVariable>
        <update_analysis>
        玩家说了相信，好感度+20，时间变为16:05。
        </update_analysis>
        <JSONPatch>
        ```json
        [
          {"op": "replace", "path": "/时间", "value": "16:05"},
          {"op": "replace", "path": "/姜来/好感度", "value": 20},
          {"op": "replace", "path": "/姜来/念念说", "value": "他真的说相信我！"}
        ]
        ```
        </JSONPatch>
        </UpdateVariable>
        """
        let applied = MVUEngine.applyUpdateVariables(from: replyWithJsonPatch, into: initStat)
        XCTAssertTrue(applied.changed)
        XCTAssertEqual(MVUEngine.resolvePath("时间", in: applied.updated), "16:05")
        XCTAssertEqual(MVUEngine.resolvePath("姜来.好感度", in: applied.updated), "20")
        XCTAssertEqual(MVUEngine.resolvePath("姜来.念念说", in: applied.updated), "他真的说相信我！")
    }

    @MainActor
    func testGlobalSessionDefaultsPersistAndAutoApplyToNewSingleAndGroupChats() throws {
        let store = TavernStore()
        let storyConn = APIConnection(name: "主剧情模型", modelName: "deepseek-chat")
        let directorConn = APIConnection(name: "快导演模型", modelName: "gemini-2.5-flash")
        let htmlConn = APIConnection(name: "独立HTML模型", modelName: "deepseek-html")
        let memoryConn = APIConnection(name: "长记忆模型", modelName: "qwen-long")
        store.workspace.apiConnections = [storyConn, directorConn, htmlConn, memoryConn]

        let alice = CharacterCard(name: "姜来")
        let bob = CharacterCard(name: "星澜")
        store.workspace.characters = [alice, bob]

        // Configure inside an existing session and sync to global defaults
        let first = store.createSession(for: alice)
        if let idx = store.workspace.sessions.firstIndex(where: { $0.id == first.id }) {
            store.workspace.sessions[idx].apiConnectionId = storyConn.id
            store.workspace.sessions[idx].directorConnectionId = directorConn.id
            store.workspace.sessions[idx].htmlRendererConnectionId = htmlConn.id
            store.workspace.sessions[idx].htmlTriggersStoryContinue = true
            store.workspace.sessions[idx].memorySummaryModelSource = .customConnection
            store.workspace.sessions[idx].memorySummaryConnectionId = memoryConn.id
            store.workspace.sessions[idx].autoSummaryInterval = 6
            store.workspace.sessions[idx].speakingMode = .roundRobin
            store.workspace.sessions[idx].maxAutoTurns = 5
            store.workspace.sessions[idx].narrativePOV = .thirdPersonLimited
            store.workspace.sessions[idx].maxContextTokensOverride = 131072
            store.workspace.sessions[idx].targetMinWordCountOverride = 3000
        }
        store.syncGlobalDefaults(from: first.id)

        // Newly created Single Chat automatically inherits ALL defaults
        let newSingle = store.createSession(for: bob)
        XCTAssertEqual(newSingle.apiConnectionId, storyConn.id)
        XCTAssertEqual(newSingle.directorConnectionId, directorConn.id)
        XCTAssertEqual(newSingle.htmlRendererConnectionId, htmlConn.id)
        XCTAssertTrue(newSingle.htmlTriggersStoryContinue)
        XCTAssertEqual(newSingle.memorySummaryModelSource, .customConnection)
        XCTAssertEqual(newSingle.memorySummaryConnectionId, memoryConn.id)
        XCTAssertEqual(newSingle.autoSummaryInterval, 6)
        XCTAssertEqual(newSingle.narrativePOV, .thirdPersonLimited)
        XCTAssertEqual(newSingle.maxContextTokensOverride, 131072)
        XCTAssertEqual(newSingle.targetMinWordCountOverride, 3000)

        // Newly created Group Chat also inherits ALL defaults
        let newGroup = store.createGroupSession(title: "自动继承测试群", characters: [alice, bob])
        XCTAssertEqual(newGroup.apiConnectionId, storyConn.id)
        XCTAssertEqual(newGroup.directorConnectionId, directorConn.id)
        XCTAssertEqual(newGroup.htmlRendererConnectionId, htmlConn.id)
        XCTAssertEqual(newGroup.speakingMode, .roundRobin)
        XCTAssertEqual(newGroup.maxAutoTurns, 5)
        XCTAssertEqual(newGroup.memorySummaryConnectionId, memoryConn.id)

        // Codable round-trip preserves defaultSessionConfig
        let encoded = try JSONEncoder().encode(store.workspace)
        let decoded = try JSONDecoder().decode(TavernWorkspaceData.self, from: encoded)
        XCTAssertEqual(decoded.defaultSessionConfig.directorConnectionId, directorConn.id)
        XCTAssertEqual(decoded.defaultSessionConfig.htmlRendererConnectionId, htmlConn.id)
        XCTAssertEqual(decoded.defaultSessionConfig.memorySummaryConnectionId, memoryConn.id)

        // Deleting a connection cleanly clears dangling default IDs
        store.deleteConnection(id: directorConn.id)
        XCTAssertNil(store.workspace.defaultSessionConfig.directorConnectionId)
    }

    func testMVUFormatMessageVariableYAMLAndIframeSandboxBridge() {
        // 1. {{format_message_variable::stat_data}} outputs clean YAML and strips $-prefixed $meta keys
        let statDict: [String: Any] = [
            "$meta": ["extensible": true],
            "日期": ["9月15日", "当前日期"],
            "姜来": [
                "$internal": "hidden",
                "好感度": 35,
                "念念说": "今天很开心"
            ]
        ]
        guard let statJSON = MVUEngine.serializeStatData(statDict) else {
            return XCTFail("Failed to serialize stat_data")
        }
        var ctx = MacroContext(
            charName: "姜来",
            userName: "旅人",
            chatVariables: ["stat_data": statJSON],
            lastMessageIndex: 4
        )
        let yamlOut = MacroEngine.render("{{format_message_variable::stat_data}}", context: &ctx)
        XCTAssertTrue(yamlOut.contains("日期: [9月15日, 当前日期]"))
        XCTAssertTrue(yamlOut.contains("好感度: 35"))
        XCTAssertFalse(yamlOut.contains("$meta"))
        XCTAssertFalse(yamlOut.contains("$internal"))

        let jsonOut = MacroEngine.render("{{get_message_variable::stat_data}}", context: &ctx)
        XCTAssertTrue(jsonOut.contains("好感度"))
        XCTAssertFalse(jsonOut.contains("$meta"))
        XCTAssertEqual(MacroEngine.render("{{lastMessageId}}", context: &ctx), "4")

        // 2. Full HTML status-bar document builds with isolated iframe sandbox + complete JS-Slash-Runner bridge
        let doc = RichMessageWebView.buildHTMLDocument(
            rawContent: "正文段落\n<!DOCTYPE html><html><head><style>.box{color:red}</style></head><body><div id='a'><div id='b'>ok</div></div><script>Mvu.getMvuData();</script></body></html>",
            textHex: "#FFFFFF",
            accentHex: "#D4AF37",
            fontSize: 15,
            lineSpacing: 5,
            customCSS: "",
            chatVariables: ["stat_data": statJSON],
            messageFloorIndex: 2,
            lastMessageFloorIndex: 4,
            messageSenderName: "姜来"
        )
        XCTAssertTrue(doc.contains("iframe.pd-sandbox-frame"))
        XCTAssertTrue(doc.contains("window.errorCatched"))
        XCTAssertTrue(doc.contains("no-referrer"))
        XCTAssertTrue(doc.contains("window.iframe_events"))
        XCTAssertTrue(doc.contains("window.tavern_events"))
        XCTAssertTrue(doc.contains("swipes_data"))
        XCTAssertTrue(doc.contains("pd-iframe-height"))
        XCTAssertTrue(doc.contains("pd-variable-write"))
        XCTAssertTrue(doc.contains("const pdFloorId = 2;"))
        XCTAssertTrue(doc.contains("const pdLastFloorId = 4;"))
    }

    func testReasoningModelMaxTokensFloorFinishReasonAndAppLogStore() {
        // 1. Legacy low max_tokens (1200) is automatically lifted to >=8192 for reasoning/DeepSeek models so thinking never starves visible output
        let deepseek = APIConnection(name: "DeepSeek", modelName: "deepseek-reasoner")
        let legacyPreset = ChatPreset(name: "Legacy", maxResponseTokens: 1200)
        XCTAssertGreaterThanOrEqual(LLMClient.effectiveMaxResponseTokens(for: deepseek, preset: legacyPreset), 8192)

        // Internal Ping / StructuredJSON presets keep their exact compact token limit
        let pingPreset = ChatPreset(name: "Ping", maxResponseTokens: 32)
        XCTAssertEqual(LLMClient.effectiveMaxResponseTokens(for: deepseek, preset: pingPreset), 32)

        // 2. Collapsible iframe shell & scrollHeight measurement exist in generated HTML document
        let doc = RichMessageWebView.buildHTMLDocument(
            rawContent: "<!DOCTYPE html><html><body><div class='card'>Status</div></body></html>",
            textHex: "#FFFFFF",
            accentHex: "#D4AF37",
            fontSize: 15,
            lineSpacing: 5,
            customCSS: ""
        )
        XCTAssertTrue(doc.contains("pd-frame-shell"))
        XCTAssertTrue(doc.contains("pd-collapsed"))
        XCTAssertTrue(doc.contains("el.scrollHeight"))

        // 3. AppLogStore records, filters, and exports timestamped diagnostics cleanly
        AppLogStore.shared.clear()
        AppLogStore.shared.log(.llm, level: .warning, "测试截断", detail: "finish_reason=length")
        AppLogStore.shared.log(.mvu, level: .info, "变量更新", detail: "好感度=20")
        XCTAssertEqual(AppLogStore.shared.snapshotEntries().count, 2)
        let llmOnly = AppLogStore.shared.exportPlainText(category: .llm)
        XCTAssertTrue(llmOnly.contains("finish_reason=length"))
        XCTAssertFalse(llmOnly.contains("好感度=20"))
        AppLogStore.shared.clear()
    }
}
