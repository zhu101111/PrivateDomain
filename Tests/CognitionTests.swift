import XCTest
@testable import PrivateDomain

final class CognitionTests: XCTestCase {
    func testPrivateSendSurvivesRoundTrip() throws {
        let a = CharacterCard(name: "甲"), b = CharacterCard(name: "乙")
        var chat = ChatSession(title: "场景", characterIds: [a.id, b.id], isGroupChat: true, chatMode: .group)
        XCTAssertTrue(chat.applyCognition(.init(target: a.id, belief: "蓝信封在树下", change: nil, requestedReply: true)))
        let saved = try JSONDecoder().decode(ChatSession.self, from: JSONEncoder().encode(chat))
        XCTAssertFalse(saved.messages.contains { $0.role == .user })
        XCTAssertTrue(saved.messages.last?.isHiddenFromPrompt == true)
        func prompt(_ card: CharacterCard) -> String {
            ContextProjector.project(session: saved, targetCharacter: card, groupCharacters: [a,b],
                persona: UserPersona(name: "人"), preset: ChatPreset(name: "默认"), lorebooks: [],
                regexScripts: [], globalVariables: [:]).messages.map(\.content).joined()
        }
        XCTAssertTrue(prompt(a).contains("蓝信封在树下"))
        XCTAssertTrue(prompt(a).contains("自然反应"))
        XCTAssertFalse(prompt(b).contains("蓝信封在树下"))
        XCTAssertFalse(prompt(b).contains("已应用修改"))
    }

    func testClearAndBranch() throws {
        let id = UUID()
        var chat = ChatSession(title: "分支", characterIds: [id])
        let root = ChatMessage(role: .user, senderName: "我", content: "你好")
        chat.appendTreeMessage(root)
        XCTAssertTrue(chat.applyCognition(.init(target: id, belief: "旧友", change: nil, requestedReply: false)))
        let first = try XCTUnwrap(chat.activeLeafMessageId)
        chat.appendTreeMessage(ChatMessage(role: .user, senderName: "我", content: "后来"), explicitParentId: root.id)
        XCTAssertEqual(CognitionEdit.current(in: chat.activeBranchMessages(), for: id), "")
        chat.switchBranch(toNodeId: first)
        XCTAssertEqual(CognitionEdit.current(in: chat.activeBranchMessages(), for: id), "旧友")
        XCTAssertTrue(chat.applyCognition(.init(target: id, belief: "", change: nil, requestedReply: false)))
        XCTAssertEqual(CognitionEdit.current(in: chat.activeBranchMessages(), for: id), "")
    }

    func testTypedState() throws {
        let id = UUID()
        var chat = ChatSession(title: "状态", characterIds: [id])
        chat.chatVariables["stat_data"] = #"{"城镇":{"声望":[3,"描述"]},"开门":true,"$meta":"x"}"#
        let fields = CognitionEdit.Field.fields(MVUEngine.deserializeStatData(chat.chatVariables["stat_data"]))
        XCTAssertFalse(fields.contains { $0.label == "$meta" })
        XCTAssertEqual(fields.first { $0.label == "开门" }?.kind, .flag)
        var field = try XCTUnwrap(fields.first { $0.path == ["城镇","声望","0"] })
        field.value = "nan"
        XCTAssertFalse(chat.applyCognition(.init(target: id, belief: "", change: field, requestedReply: false)))
        XCTAssertTrue(chat.messages.isEmpty)
        field.value = "71"
        XCTAssertTrue(chat.applyCognition(.init(target: id, belief: "", change: field, requestedReply: false)))
        let data = MVUEngine.deserializeStatData(chat.messages.last?.stateSnapshot?.chatVariables["stat_data"])
        XCTAssertTrue(CognitionEdit.Field.fields(data).contains(field))
    }

    func testClearGroupNarrationInBothModes() {
        let a = CharacterCard(name: "甲"), b = CharacterCard(name: "乙")
        var chat = ChatSession(title: "场景", characterIds: [a.id,b.id], isGroupChat: true, chatMode: .group)
        for god in [true,false] {
            chat.godMode = god
            let result = ContextProjector.project(session: chat, targetCharacter: a, groupCharacters: [a,b],
                persona: UserPersona(name: "玩家"), preset: ChatPreset(name: "默认"), lorebooks: [],
                regexScripts: [], globalVariables: [:])
            let text = result.messages.map(\.content).joined()
            XCTAssertTrue(text.contains("谁对谁做了什么"))
            XCTAssertTrue(text.contains("不得替他人编造"))
            XCTAssertFalse(text.contains("环境变化只作为感官体验"))
        }
    }

    func testOrdinaryChat() {
        XCTAssertTrue(CognitionEdit.directWrite("把她的爱意值拉满"))
        XCTAssertTrue(CognitionEdit.directWrite("好感度=100"))
        XCTAssertTrue(CognitionEdit.directWrite("{{setvar::x::1}}"))
        XCTAssertFalse(CognitionEdit.directWrite("如果好感度拉满了会怎样？"))
        XCTAssertFalse(CognitionEdit.directWrite("我把弓拉满，等着他。"))
    }
}
