import XCTest
@testable import PrivateDomain

final class TavernEngineTests: XCTestCase {

    func testMacroEngineCoreAndVariables() {
        var ctx = MacroContext(
            charName: "苏晚晴",
            userName: "阿明",
            personaDescription: "持怀表的旅人",
            lastUserMessage: "你好"
        )
        let template = "{{char}}看向{{user}}（<USER>），回复：{{lastUserMessage}}。{{setvar::hp::100}}{{addvar::hp::-15}}当前HP={{getvar::hp}}{{setglobalvar::world::雾港}}，地点={{getglobalvar::world}}"
        let rendered = MacroEngine.render(template, context: &ctx)

        XCTAssertEqual(rendered, "苏晚晴看向阿明（阿明），回复：你好。当前HP=85，地点=雾港")
        XCTAssertEqual(ctx.chatVariables["hp"], "85")
        XCTAssertEqual(ctx.globalVariables["world"], "雾港")
    }

    func testMacroEngineRandomAndRoll() {
        var ctx = MacroContext(charName: "A", userName: "B")
        let choice = MacroEngine.render("{{random::晴天::雨夜::大雾}}", context: &ctx)
        XCTAssertTrue(["晴天", "雨夜", "大雾"].contains(choice))

        let rollStr = MacroEngine.render("{{roll::2d6}}", context: &ctx)
        let rollVal = Int(rollStr) ?? 0
        XCTAssertTrue((2...12).contains(rollVal))
    }

    func testRegexEngineJSStyleFlagsAndScope() {
        let displayOnly = RegexScript(
            scriptName: "隐藏调试标签",
            findRegex: "/\\[debug:.*?\\]/gi",
            replaceString: "",
            placement: [.aiOutput],
            markdownOnly: true,
            promptOnly: false
        )
        var ctx = MacroContext(charName: "苏晚晴", userName: "旅人")
        let input = "晚安，[DEBUG:state=1]{{user}}。"

        let forDisplay = RegexEngine.apply([displayOnly], to: input, placement: .aiOutput, forPrompt: false, macroContext: &ctx)
        XCTAssertEqual(forDisplay, "晚安，{{user}}。")

        let forPrompt = RegexEngine.apply([displayOnly], to: input, placement: .aiOutput, forPrompt: true, macroContext: &ctx)
        XCTAssertEqual(forPrompt, input)
    }

    func testThinkingExtractionClosedAndStreaming() {
        let closed = "<think>先分析对方意图\n再组织温柔语气</think>\n「请进吧，外面冷。」"
        let res1 = RegexEngine.extractThinking(from: closed)
        XCTAssertTrue(res1.thinking.contains("先分析对方意图"))
        XCTAssertEqual(res1.visibleContent, "「请进吧，外面冷。」")

        let streamingOpen = "<thinking>正在推演剧情分支"
        let res2 = RegexEngine.extractThinking(from: streamingOpen)
        XCTAssertEqual(res2.thinking, "正在推演剧情分支")
        XCTAssertEqual(res2.visibleContent, "")
    }

    func testLorebookMatcherConstantSelectiveAndRecursive() {
        let e1 = LorebookEntry(comment: "常驻", keys: [], content: "星灯酒馆禁武。", isConstant: true, position: .beforeChar)
        let e2 = LorebookEntry(comment: "钟楼", keys: ["钟楼"], content: "钟楼与银色怀表相连。", position: .afterChar)
        let e3 = LorebookEntry(comment: "怀表", keys: ["怀表"], content: "银色怀表可开启邻域夹层。", position: .atDepth, depth: 2)
        let e4 = LorebookEntry(comment: "选择性", keys: ["密室"], secondaryKeys: ["钥匙"], content: "密室需铜钥匙开启。", isSelective: true)

        let book = Lorebook(name: "测试书", scanDepth: 4, tokenBudget: 2000, recursiveScanning: true, entries: [e1, e2, e3, e4])
        let matched = LorebookMatcher.match(lorebooks: [book], recentMessages: ["刚才路过钟楼，顺便问起密室"])

        XCTAssertEqual(matched.beforeChar.map(\.comment), ["常驻"])
        XCTAssertEqual(matched.afterChar.map(\.comment), ["钟楼"])
        // Recursive scan picks up e3 ("怀表") mentioned inside e2's content
        XCTAssertEqual(matched.atDepth.map(\.comment), ["怀表"])
        // Selective e4 does NOT trigger because secondary key "钥匙" is absent
        XCTAssertEqual(matched.totalCount, 3)
    }

    func testPromptAssemblerOrderGroupAndDepthInjection() {
        let ws = SampleDataFactory.makeInitialWorkspace()
        let char1 = ws.characters[0]
        let char2 = ws.characters[1]
        let persona = ws.personas[0]
        let preset = ws.presets[0]
        let lore = ws.lorebooks[0]

        var session = ChatSession(
            title: "群聊测试",
            characterIds: [char1.id, char2.id],
            isGroupChat: true,
            messages: [
                ChatMessage(role: .user, senderName: persona.name, content: "你们听见雾港钟楼响了吗？"),
                ChatMessage(role: .assistant, senderName: char1.displayName, speakerCharacterId: char1.id, content: "听见了，第十三声。")
            ],
            memorySummary: "三人初次在雨夜酒馆聚首。",
            authorNote: "保持悬疑克制的氛围",
            authorNoteDepth: 1
        )
        session.attachedLorebookIds = [lore.id]

        let result = PromptAssembler.assemble(
            session: session,
            activeCharacter: char2,
            groupCharacters: [char1, char2],
            persona: persona,
            preset: preset,
            lorebooks: [lore],
            regexScripts: [],
            globalVariables: [:],
            isContinueMode: true
        )

        XCTAssertGreaterThan(result.estimatedPromptTokens, 50)
        XCTAssertEqual(result.triggeredLorebookCount, 2)
        XCTAssertTrue(result.messages.contains(where: { $0.content.contains("[群聊模式]") && $0.content.contains(char2.displayName) }))
        XCTAssertTrue(result.messages.contains(where: { $0.content.contains("[作者注释]") }))
        XCTAssertTrue(result.messages.contains(where: { $0.content.contains("长记忆与剧情总结") }))
        XCTAssertTrue(result.messages.last?.content.contains("自然续写") == true)
    }

    func testBackwardCompatibleCodableDefaults() throws {
        let minimalCharJSON = Data("{\"name\":\"旧版角色\"}".utf8)
        let card = try JSONDecoder().decode(CharacterCard.self, from: minimalCharJSON)
        XCTAssertEqual(card.name, "旧版角色")
        XCTAssertEqual(card.alternateGreetings, [])
        XCTAssertEqual(card.sourceSpec, .v2)

        let minimalWorkspaceJSON = Data("{}".utf8)
        let ws = try JSONDecoder().decode(TavernWorkspaceData.self, from: minimalWorkspaceJSON)
        XCTAssertEqual(ws.schemaVersion, 1)
        XCTAssertTrue(ws.autoCollapseThinking)
        XCTAssertEqual(ws.characters.count, 0)
    }

    func testZipArchiveCreateAndExtractMultipleEntries() throws {
        let e1 = ZipEntry(path: "card.json", data: Data("{\"name\":\"测试\"}".utf8))
        let e2 = ZipEntry(path: "assets/icon/main.bin", data: Data([1, 2, 3, 4, 5, 6, 7, 8]))
        let archive = ZipArchiveCodec.createArchive(entries: [e1, e2])
        let extracted = try ZipArchiveCodec.extractEntries(from: archive)

        XCTAssertEqual(extracted.count, 2)
        XCTAssertEqual(extracted[0].path, "card.json")
        XCTAssertEqual(extracted[1].data, e2.data)
    }

    func testAPIRouteRoundRobinAndSequentialFailover() {
        let c1 = APIConnection(name: "A")
        let c2 = APIConnection(name: "B")
        let c3 = APIConnection(name: "C")
        let available = [c1, c2, c3]

        let rr = APIRoute(name: "轮询", strategy: .smartRoundRobin, connectionIds: [c1.id, c2.id, c3.id], roundRobinCursor: 1)
        XCTAssertEqual(rr.orderedCandidateIds(available: available), [c2.id, c3.id, c1.id])

        let seq = APIRoute(name: "故障转移", strategy: .sequentialFailover, connectionIds: [c1.id, c2.id, c3.id], roundRobinCursor: 2)
        XCTAssertEqual(seq.orderedCandidateIds(available: available), [c1.id, c2.id, c3.id])
    }

    func testCharacterGreetingsStartTagSplitting() {
        let raw = "第一条开场白\n<START>\n第二条开场白\n<START>\n\n第三条开场白"
        let result = CharacterEditorView.splitGreetings(raw)
        XCTAssertEqual(result.first, "第一条开场白")
        XCTAssertEqual(result.alternates, ["第二条开场白", "第三条开场白"])
    }

    func testChatSessionStatsCalculation() {
        let threeDaysAgo = Calendar.current.date(byAdding: .day, value: -3, to: Date()) ?? Date()
        let m1 = ChatMessage(role: .assistant, senderName: "A", content: "你好世界")
        let m2 = ChatMessage(role: .user, senderName: "B", content: "123456")
        let session = ChatSession(title: "测试", characterIds: [], messages: [m1, m2], createdAt: threeDaysAgo)
        let stats = session.computeStats()
        XCTAssertEqual(stats.companionDays, 3)
        XCTAssertEqual(stats.messageCount, 2)
        XCTAssertEqual(stats.totalCharacters, 10)
    }

    func testLongMemoryDisabledSkipsSummaryInjection() {
        let ws = SampleDataFactory.makeInitialWorkspace()
        var session = ws.sessions[0]
        session.memorySummary = "应当被跳过的隐藏记忆"
        session.longMemoryEnabled = false

        let result = PromptAssembler.assemble(
            session: session,
            activeCharacter: ws.characters[0],
            groupCharacters: [ws.characters[0]],
            persona: ws.personas[0],
            preset: ws.presets[0],
            lorebooks: [],
            regexScripts: [],
            globalVariables: [:]
        )
        XCTAssertFalse(result.messages.contains(where: { $0.content.contains("应当被跳过的隐藏记忆") }))
    }
}
