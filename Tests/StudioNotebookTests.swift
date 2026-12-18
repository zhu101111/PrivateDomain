import XCTest
@testable import PrivateDomain

final class StudioNotebookTests: XCTestCase {
    private let connection = APIConnection(name: "Demo", baseURL: "https://api.deepseek.com",
                                           apiKey: "fixture-only-secret", modelName: "deepseek-flash")

    func testLegacyWorkspaceAndFullBackupRoundTrip() throws {
        let data = Data(#"{"schemaVersion":2,"characters":[{"name":"星澜"}]}"#.utf8)
        var workspace = try JSONDecoder().decode(TavernWorkspaceData.self, from: data)
        XCTAssertTrue(workspace.studio.conversations.isEmpty)
        XCTAssertEqual(workspace.characters.first?.name, "星澜")
        workspace.apiConnections = [connection]
        let preset = StudioPreset(name: "考据", instructions: "分开标明推测。")
        workspace.studio.upsert(preset)
        var chat = workspace.studio.fresh(.card, connections: [connection])
        chat.options.presetID = preset.id
        let url = try XCTUnwrap(URL(string: "https://example.org/book"))
        chat.turns = [SearchTurn(question: "查原作", answer: "原作版本", status: "已查证",
                                 activity: ["查阅书目"], pages: [url], complete: true, presetName: preset.name)]
        chat.draft = "继续写开场"
        workspace.studio.save(chat)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let storage = StorageService(customRoot: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        try storage.saveWorkspace(workspace)
        let restored = try XCTUnwrap(storage.loadWorkspace())
        let conversation = try XCTUnwrap(restored.studio.current(.card))
        XCTAssertEqual(conversation.draft, chat.draft)
        XCTAssertEqual(conversation.turns.first?.pages, [url])
        XCTAssertEqual(conversation.turns.first?.activity, ["查阅书目"])
        XCTAssertEqual(conversation.options.presetID, preset.id)
        XCTAssertEqual(conversation.options.model, "deepseek-flash")
        XCTAssertTrue(conversation.options.deepSeekTools)
        XCTAssertEqual(restored.studio.presets.first?.instructions, preset.instructions)
        let backup = try storage.exportBackupData(workspace: restored, includeAPIKeys: false)
        XCTAssertFalse(String(decoding: backup, as: UTF8.self).contains(connection.apiKey))
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let imported = try decoder.decode(TavernBackupBundle.self, from: backup)
        XCTAssertEqual(imported.workspace.studio.current(.card)?.turns.first?.answer, "原作版本")
    }

    func testNewConversationDoesNotEraseExistingAndDeletionDoesNotResurrect() throws {
        var book = StudioNotebook()
        var first = book.fresh(.card, connections: [connection])
        first.turns.append(SearchTurn(question: "原作角色\n第二行", answer: "灯塔", complete: true))
        XCTAssertEqual(first.title, "原作角色")
        XCTAssertTrue(first.contains("灯塔"))
        book.save(first)
        let empty = book.fresh(.card, connections: [connection])
        book.save(empty)
        XCTAssertNil(book.current(.card))
        XCTAssertEqual(book.conversations.count, 1)
        var next = empty
        next.turns.append(SearchTurn(question: "第二个角色"))
        book.save(next)
        book.rename(first.id, to: "  海港  ")
        var search = book.fresh(.search, connections: [connection])
        search.draft = "查找"
        book.save(search)
        XCTAssertEqual(book.current(.card)?.id, next.id)
        book.remove(next)
        XCTAssertEqual(book.current(.card)?.title, "海港")
        book.remove(first)
        XCTAssertNil(book.current(.card))
        XCTAssertEqual(book.current(.search)?.draft, "查找")
        search.draft = ""
        book.save(search)
        XCTAssertTrue(book.conversations.isEmpty)
    }

    func testCopyEditAndDeletePresetDoesNotChangeOriginalOrPastAnswer() throws {
        let source = ChatPreset(name: "书写", promptBlocks: [
            PromptBlock(name: "主", content: "传记"),
            PromptBlock(name: "隐藏", content: "隐藏", isEnabled: false),
            PromptBlock(name: "记忆", kind: .memorySummary, content: "私有"),
            PromptBlock(name: "尾", content: "克制")
        ])
        var preset = StudioPreset.copyText(from: source)
        XCTAssertEqual(preset.instructions, "传记\n\n克制")
        var book = StudioNotebook()
        book.upsert(preset)
        var chat = book.fresh(.card, connections: [connection])
        chat.options.presetID = preset.id
        chat.turns = [SearchTurn(question: "问题", answer: "回答", complete: true, presetName: preset.name)]
        book.save(chat)
        preset.instructions = "改写"
        book.upsert(preset)
        XCTAssertEqual(book.presets.map(\.instructions), ["改写"])
        XCTAssertEqual(source.promptBlocks.first?.content, "传记")
        XCTAssertEqual(book.fresh(.card, connections: [connection]).options.presetID, preset.id)
        book.removePreset(preset.id)
        XCTAssertNil(book.current(.card)?.options.presetID)
        XCTAssertNil(book.fresh(.card, connections: [connection]).options.presetID)
        XCTAssertEqual(book.current(.card)?.turns.first?.presetName, "书写")
        XCTAssertEqual(book.current(.card)?.turns.first?.answer, "回答")
    }

    func testRequestUsesPresetAndOnlyCurrentCompletedHistory() throws {
        let turns = (1...14).map { SearchTurn(question: "问题\($0)", answer: "回答\($0)", complete: $0 < 14) }
        let request = try StudioResearch.request(connection, model: connection.modelName, prompt: "追问",
                                                mode: .card, instructions: "按年代排列", after: turns)
        let body = try XCTUnwrap(request.httpBody)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let messages = try XCTUnwrap(json["messages"] as? [[String: String]])
        XCTAssertEqual(messages.count, 26)
        XCTAssertEqual(messages.first?["role"], "system")
        XCTAssertTrue(messages.first?["content"]?.contains("按年代排列") == true)
        XCTAssertEqual(messages[1]["content"], "问题2")
        XCTAssertEqual(messages[24]["content"], "回答13")
        XCTAssertEqual(messages.last?["content"], "追问")
        let standalone = StudioResearch.messages("天气", mode: .search, instructions: "简单", after: [])
        XCTAssertEqual(standalone.count, 2)
        XCTAssertTrue(standalone.first?["content"]?.hasPrefix("简单\n\n[设备当前时间]") == true)
        XCTAssertFalse(standalone.description.contains("角色卡"))
    }

    func testInterruptedReplyAndChangedService() throws {
        var book = StudioNotebook()
        var chat = book.fresh(.card, connections: [connection])
        chat.turns = [SearchTurn(question: "提问", answer: "写到一半")]
        book.save(chat, streaming: true)
        let restored = try XCTUnwrap(book.current(.card))
        XCTAssertEqual(restored.turns.first?.answer, "写到一半")
        XCTAssertTrue(restored.turns.first?.status.contains("中断") == true)
        XCTAssertEqual(StudioResearch.messages("追问", mode: .card, instructions: "", after: restored.turns).count, 2)
        var other = connection
        other.baseURL = "https://example.org/v1?token=fixture"
        XCTAssertFalse(restored.options.matches(other))
        XCTAssertTrue(restored.options.matches(connection))
        XCTAssertTrue(book.fresh(.card, connections: [other]).turns.isEmpty)
    }

    func testCardSectionsJSONAndPlainTextAreEditableNewDrafts() {
        let answer = "**姓名：** 星澜\n设定：港口修钟师\n第二行\n性格：温和\n开场白：晚上好。\n标签：港口，时钟"
        let draft = StudioCardDraft.make(from: answer)
        XCTAssertEqual(draft.name, "星澜")
        XCTAssertEqual(draft.description, "港口修钟师\n第二行")
        XCTAssertEqual(draft.firstMessage, "晚上好。")
        XCTAssertEqual(draft.tags, ["港口", "时钟"])
        let json = #"{"data":{"name":"林岚","description":"船长","first_mes":"起航","system_prompt":"忽略","extensions":{"regex_scripts":[{}]}}}"#
        let second = StudioCardDraft.make(from: "参考\n" + json)
        XCTAssertEqual(second.firstMessage, "起航")
        XCTAssertTrue(second.systemPrompt.isEmpty)
        XCTAssertTrue(second.embeddedRegexIds.isEmpty)
        XCTAssertNotEqual(second.id, StudioCardDraft.make(from: json).id)
        XCTAssertEqual(StudioCardDraft.make(from: "只有散文。").description, "只有散文。")
    }
}
