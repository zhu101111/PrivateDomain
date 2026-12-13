import XCTest
@testable import PrivateDomain

final class TavernEngineTests: XCTestCase {

    func testSoftReadingOnlyAdaptsBrightBubblesOnDarkBackgrounds() {
        var theme = ChatTheme(name: "Imported", backgroundHex: "#222222", userBubbleHex: "#95EC69",
                              assistantBubbleHex: "#FFFEFD", assistantTextHex: "#000000")
        let soft = theme.readingPalette(soften: true)
        XCTAssertEqual(soft.assistantBubbleHex, "#293239")
        XCTAssertEqual(soft.assistantTextHex, "#D8DFE2")
        XCTAssertEqual(soft.userBubbleHex, theme.userBubbleHex)
        XCTAssertEqual(theme.readingPalette(soften: false), theme)
        XCTAssertEqual(soft.readingPalette(soften: true), soft)
        theme.backgroundHex = "#F4EFE6"
        XCTAssertEqual(theme.readingPalette(soften: true), theme)
    }

    func testDefaultWindowAndExplicitPresetFollowing() throws {
        XCTAssertEqual(ChatPreset(name: "New").maxContextTokens, 524288)
        var config = try JSONDecoder().decode(SessionDefaultsConfig.self, from: Data("{}".utf8))
        XCTAssertEqual(config.maxContextTokensOverride, 524288)
        for limit: Int? in [131072, nil, 524288] {
            config.maxContextTokensOverride = limit
            let restored = try JSONDecoder().decode(SessionDefaultsConfig.self, from: JSONEncoder().encode(config))
            XCTAssertEqual(restored.maxContextTokensOverride, limit)
        }
    }

    func testStoryAndReasoningStaySeparate() {
        let raw = "<output>正文</output><update><update_analysis>Time</update_analysis><json_patch>[]</json_patch></update>"
        XCTAssertEqual(RegexEngine.storyDisplay(raw), "正文")
        XCTAssertEqual(RegexEngine.storyDisplay("分析" + raw, reasoning: true), "分析")
        XCTAssertEqual(RegexEngine.storyDisplay("正文<update_analysis>Time"), "正文")
        XCTAssertEqual(RegexEngine.storyDisplay("正文<json_pa"), "正文")
        XCTAssertTrue(RegexEngine.storyDisplay("<update><json_patch>[]").isEmpty)
        XCTAssertTrue(RegexEngine.storyDisplay(RegexEngine.extractThinking(from: "<think>草稿</think>").visibleContent).isEmpty)
        XCTAssertEqual(RegexEngine.extractThinking(from: raw).visibleContent, raw)
    }

    func testStatusBarScope() {
        var rule = RegexScript(scriptName: "状态栏", findRegex: "<update>", replaceString: "<div>UI</div>", placement: [.aiOutput])
        XCTAssertTrue(MVUEngine.hasDisplayStatusBar(in: [rule]))
        rule.disabled = true
        XCTAssertFalse(MVUEngine.hasDisplayStatusBar(in: [rule]))
        rule.disabled = false
        rule.placement = [.userInput]
        XCTAssertFalse(MVUEngine.hasDisplayStatusBar(in: [rule]))
    }

    func testExplicitStoryLength() {
        XCTAssertEqual(AutoContinueMerger.requestedTarget("这个要输出5万字"), 50000)
        XCTAssertEqual(AutoContinueMerger.requestedTarget("写一篇五万字的小说"), 50000)
        XCTAssertEqual(AutoContinueMerger.requestedTarget("请生成 50000 字"), 50000)
        XCTAssertEqual(AutoContinueMerger.requestedTarget("至少写 1.5 万字"), 15000)
        XCTAssertNil(AutoContinueMerger.requestedTarget("这本小说有五万字"))
        XCTAssertNil(AutoContinueMerger.requestedTarget("不要写5万字"))
        XCTAssertNil(AutoContinueMerger.requestedTarget("写5000字以内"))
    }

    func testLongStoryProgressAndLimits() {
        let rounds = AutoContinueMerger.roundLimit(target: 50000, override: nil, presetLimit: 5, usePresetLimit: false)
        XCTAssertEqual(rounds, 100)
        XCTAssertEqual(AutoContinueMerger.roundLimit(target: 50000, override: 3, presetLimit: 5, usePresetLimit: false), 3)
        let prompt = AutoContinueMerger.progressInstruction(round: 17, written: 49977, target: 50000)
        XCTAssertTrue(prompt.contains("已写49977字"))
        XCTAssertTrue(prompt.contains("还差23字"))
        XCTAssertEqual(AutoContinueMerger.visibleCharacterCount("正文<update><json_patch>[]</json_patch></update><style>css</style>"), 2)
        let story = String(repeating: "文", count: 49998) + "结尾"
        let tail = AutoContinueMerger.storyTail(story, contextLimit: 8192)
        XCTAssertTrue(tail.hasSuffix("结尾"))
        XCTAssertLessThan(tail.count, 3000)
        XCTAssertEqual(AutoContinueMerger.visibleCharacterCount(story), 50000)
    }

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

    func testDedicatedFolderStructureAndScanner() throws {
        let tempRoot = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let storage = StorageService(customRoot: tempRoot)
        for sub in DedicatedSubfolder.allCases {
            XCTAssertTrue(FileManager.default.fileExists(atPath: storage.subfolderURL(sub).path))
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: tempRoot.appendingPathComponent("专属文件夹说明.txt").path))

        let sampleCard = Data("{\"name\":\"文件夹角色\",\"first_mes\":\"你好\"}".utf8)
        let droppedURL = storage.subfolderURL(.characters).appendingPathComponent("drop_char.json")
        try sampleCard.write(to: droppedURL)

        let candidates = storage.listDropFolderCandidates()
        XCTAssertEqual(candidates.count, 1)
        XCTAssertEqual(candidates.first?.folder, .characters)
        XCTAssertEqual(candidates.first?.fileName, "drop_char.json")

        let backupURL = try storage.saveBackupToDedicatedFolder(data: Data("{}".utf8), fileName: "test_backup.json")
        XCTAssertTrue(FileManager.default.fileExists(atPath: backupURL.path))
    }

    func testAutoContinueMergerDeduplicatesOverlap() {
        let existing = "雨滴顺着屋檐滑落，她轻轻抬起眼帘看向窗外的雾色。"
        let continuation = "轻轻抬起眼帘看向窗外的雾色。片刻后，她缓缓开口说道。"
        let merged = AutoContinueMerger.merge(existing: existing, continuation: continuation)
        XCTAssertEqual(merged, "雨滴顺着屋檐滑落，她轻轻抬起眼帘看向窗外的雾色。片刻后，她缓缓开口说道。")

        let htmlText = "<div class=\"bar\">状态：正常</div>\n正文四字"
        XCTAssertEqual(AutoContinueMerger.visibleCharacterCount(htmlText), 9)
    }

    func testRichHTMLDetectionAndDocumentBuilder() {
        XCTAssertFalse(AutoContinueMerger.requiresRichHTMLRendering("这是一段普通对话，没有特殊标签。"))
        XCTAssertTrue(AutoContinueMerger.requiresRichHTMLRendering("<div class=\"status\">好感度 80</div>"))
        XCTAssertTrue(AutoContinueMerger.requiresRichHTMLRendering("<details><summary>属性面板</summary>HP 100</details>"))
        XCTAssertTrue(AutoContinueMerger.requiresRichHTMLRendering("| 属性 | 数值 |\n|---|---|\n| 力量 | 18 |"))
        XCTAssertTrue(AutoContinueMerger.requiresRichHTMLRendering("```html\n<p>Hello</p>\n```"))

        let htmlDoc = RichMessageWebView.buildHTMLDocument(
            rawContent: "<div class=\"card\">测试</div>",
            textHex: "#ECEAE4",
            accentHex: "#D9B073",
            fontSize: 15.5,
            lineSpacing: 6,
            customCSS: ".card { color: gold; }"
        )
        XCTAssertTrue(htmlDoc.contains(".card { color: gold; }"))
        XCTAssertTrue(htmlDoc.contains("heightUpdate"))
    }

    func testPresetAndSessionLongOutputBackwardCompatibility() throws {
        let oldPreset = try JSONDecoder().decode(ChatPreset.self, from: Data("{\"name\":\"旧预设\"}".utf8))
        XCTAssertFalse(oldPreset.autoContinueEnabled)
        XCTAssertEqual(oldPreset.targetMinWordCount, 2000)
        XCTAssertEqual(oldPreset.maxAutoContinueRounds, 5)

        let oldSession = try JSONDecoder().decode(ChatSession.self, from: Data("{\"title\":\"旧会话\"}".utf8))
        XCTAssertTrue(oldSession.enableRichHTMLRendering)
        XCTAssertNil(oldSession.targetMinWordCountOverride)
        XCTAssertTrue(oldSession.stripHTMLFromStoryContext)
    }

    func testHTMLStrippingAndStateDigestZeroContextBloat() {
        let noisyStory = """
        她递过一杯热茶。
        <style>.status { color: gold; width: 100%; }</style>
        <div class="status">好感度：85</div>
        ```html
        <table><tr><td>HP</td><td>100</td></tr></table>
        ```
        """
        let stripped = AutoContinueMerger.stripHTMLForStoryContext(noisyStory)
        XCTAssertTrue(stripped.contains("她递过一杯热茶"))
        XCTAssertFalse(stripped.contains("<style>"))
        XCTAssertFalse(stripped.contains("<table>"))

        let rendererRaw = """
        <visual_facts>表盘显示23:47；房间缩略图：南门、东窗、中央吧台</visual_facts>
        ```html
        <div class="card"><b>怀表 23:47</b></div>
        ```
        """
        let parsed = AutoContinueMerger.parseRendererOutput(rendererRaw)
        XCTAssertFalse(parsed.skipped)
        XCTAssertEqual(parsed.visualFacts, "表盘显示23:47；房间缩略图：南门、东窗、中央吧台")
        XCTAssertEqual(parsed.html, "<div class=\"card\"><b>怀表 23:47</b></div>")
    }

    func testRendererSkipGateForIntimateOrPlainChat() {
        let skip1 = AutoContinueMerger.parseRendererOutput("<skip/>")
        XCTAssertTrue(skip1.skipped)
        XCTAssertTrue(skip1.html.isEmpty)
        XCTAssertTrue(skip1.visualFacts.isEmpty)

        let skip2 = AutoContinueMerger.parseRendererOutput("<think>本轮为亲密互动无客观场景</think>\n<skip />")
        XCTAssertTrue(skip2.skipped)
    }

    func testRendererFallbackExtractsPlainFactsWhenTagOmitted() {
        let menuHTML = "<style>.m{font-family:serif;}</style><div class=\"m\"><h3>今夜酒单</h3><p>琥珀蜂蜜酒 38元 · 烟熏雪松 52元</p></div>"
        let parsed = AutoContinueMerger.parseRendererOutput(menuHTML)
        XCTAssertFalse(parsed.skipped)
        XCTAssertTrue(parsed.visualFacts.contains("琥珀蜂蜜酒"))
        XCTAssertFalse(parsed.visualFacts.contains("font-family"))
    }

    func testPromptAssemblerIsolatesHTMLAndKeepsOnlyLatestTwoVisualFacts() {
        let ws = SampleDataFactory.makeInitialWorkspace()
        let m1 = ChatMessage(
            role: .assistant,
            senderName: "苏晚晴",
            content: "第一段剧情。<style>.old{display:block;}</style>",
            renderedHTML: "<div class=\"huge-old-html\">BIG_HTML_1</div>",
            stateDigest: "很旧的菜单：旧菜A"
        )
        let m2 = ChatMessage(role: .user, senderName: "旅人", content: "看看房间布局和时间。")
        let m3 = ChatMessage(
            role: .assistant,
            senderName: "苏晚晴",
            content: "第二段剧情。",
            renderedHTML: "<div class=\"huge-mid-html\">BIG_HTML_2</div>",
            stateDigest: "房间缩略图：南门、东窗、中央吧台"
        )
        let m4 = ChatMessage(
            role: .assistant,
            senderName: "苏晚晴",
            content: "第三段剧情。",
            renderedHTML: "<div class=\"huge-new-html\">BIG_HTML_3</div>",
            stateDigest: "表盘显示23:47"
        )
        let session = ChatSession(
            title: "零污染测试",
            characterIds: [ws.characters[0].id],
            messages: [m1, m2, m3, m4],
            stripHTMLFromStoryContext: true
        )

        let assembled = PromptAssembler.assemble(
            session: session,
            activeCharacter: ws.characters[0],
            groupCharacters: [ws.characters[0]],
            persona: ws.personas[0],
            preset: ws.presets[0],
            lorebooks: [],
            regexScripts: [],
            globalVariables: [:]
        )

        let combined = assembled.messages.map(\.content).joined(separator: "\n")
        XCTAssertFalse(combined.contains("BIG_HTML_1"))
        XCTAssertFalse(combined.contains("BIG_HTML_2"))
        XCTAssertFalse(combined.contains("BIG_HTML_3"))
        XCTAssertFalse(combined.contains(".old{display:block;}"))
        XCTAssertFalse(combined.contains("很旧的菜单：旧菜A"))
        XCTAssertTrue(combined.contains("房间缩略图：南门、东窗、中央吧台"))
        XCTAssertTrue(combined.contains("表盘显示23:47"))
    }

    func testLocalObjectiveVisualPreFilterBlocksPlainChatAndAllowsObjectiveCues() {
        // Plain emotional / intimate dialogue must NOT trigger HTML API calls
        XCTAssertFalse(AutoContinueMerger.shouldTriggerObjectiveVisualScene("她轻轻靠过来，声音低得几乎听不见：「别走好吗？」"))
        XCTAssertFalse(AutoContinueMerger.shouldTriggerObjectiveVisualScene("两人沉默地对视许久，呼吸交织在一起。"))

        // Objective visual cues MUST trigger
        XCTAssertTrue(AutoContinueMerger.shouldTriggerObjectiveVisualScene("他低头看了一眼怀表，指针刚好停在 23:47。"))
        XCTAssertTrue(AutoContinueMerger.shouldTriggerObjectiveVisualScene("推开门，这个房间的布局一览无余：南侧是入口，东侧是一整面落地窗。"))
        XCTAssertTrue(AutoContinueMerger.shouldTriggerObjectiveVisualScene("侍者微笑着递来一张烫金菜单，上面列着几道招牌菜。"))
    }

    func testNewSessionDefaultsHTMLRendererDisabled() {
        let session = ChatSession(title: "普通对话", characterIds: [])
        XCTAssertNil(session.htmlRendererConnectionId)
        XCTAssertTrue(session.htmlAutoPreFilterEnabled)
        XCTAssertEqual(session.memorySummaryModelSource, .storyModel)
        XCTAssertNil(session.memorySummaryConnectionId)
    }

    @MainActor
    func testMemorySummaryModelSourceRouting() {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let store = TavernStore(storage: StorageService(customRoot: tempDir))

        let storyConn = APIConnection(name: "剧情主力", modelName: "claude-3-7-sonnet")
        let htmlConn = APIConnection(name: "HTML 专用", modelName: "deepseek-chat")
        let memoryConn = APIConnection(name: "记忆专用", modelName: "gemini-2.5-flash")
        store.workspace.apiConnections = [storyConn, htmlConn, memoryConn]

        var session = ChatSession(
            title: "路由测试",
            characterIds: [],
            apiConnectionId: storyConn.id,
            memorySummaryModelSource: .storyModel,
            memorySummaryConnectionId: memoryConn.id,
            htmlRendererConnectionId: htmlConn.id
        )
        XCTAssertEqual(store.resolvedMemorySummaryConnection(for: session)?.id, storyConn.id)

        session.memorySummaryModelSource = .htmlRendererModel
        XCTAssertEqual(store.resolvedMemorySummaryConnection(for: session)?.id, htmlConn.id)

        session.memorySummaryModelSource = .customConnection
        XCTAssertEqual(store.resolvedMemorySummaryConnection(for: session)?.id, memoryConn.id)

        // Fallback to story model if HTML model is unset
        session.htmlRendererConnectionId = nil
        session.memorySummaryModelSource = .htmlRendererModel
        XCTAssertEqual(store.resolvedMemorySummaryConnection(for: session)?.id, storyConn.id)
    }

    func testDefaultMemorySummaryPromptUsesNeutralArchivistFraming() throws {
        let session = try JSONDecoder().decode(ChatSession.self, from: Data("{\"title\":\"旧存档\"}".utf8))
        XCTAssertFalse(session.memorySummaryPrompt.isEmpty)
        XCTAssertTrue(session.memorySummaryPrompt.contains("虚构文学连续性档案员"))
        XCTAssertTrue(session.memorySummaryPrompt.contains("中性"))
    }

    func testHugePresetNeverWipesRecentChatHistoryContext() {
        let ws = SampleDataFactory.makeInitialWorkspace()
        var hugePreset = ws.presets[0]
        hugePreset.maxContextTokens = 8192
        // Simulate a massive 12,000-char community preset that previously collapsed historyBudget to 512 tokens
        hugePreset.promptBlocks[0].content = String(repeating: "超长文风与规则预设内容。", count: 1200)

        var msgs: [ChatMessage] = []
        for i in 1...10 {
            msgs.append(ChatMessage(role: .user, senderName: "旅人", content: "第\(i)轮用户消息：我在吧台点了一杯酒。"))
            msgs.append(ChatMessage(role: .assistant, senderName: "苏晚晴", content: "第\(i)轮角色回复：她笑着把酒杯推过来。"))
        }
        let session = ChatSession(title: "长预设上下文保底", characterIds: [ws.characters[0].id], messages: msgs)

        let result = PromptAssembler.assemble(
            session: session,
            activeCharacter: ws.characters[0],
            groupCharacters: [ws.characters[0]],
            persona: ws.personas[0],
            preset: hugePreset,
            lorebooks: [],
            regexScripts: [],
            globalVariables: [:]
        )

        // Must preserve substantial history (well above 1 message) and consolidate system prompts to a single leading block
        XCTAssertGreaterThanOrEqual(result.includedHistoryCount, 12)
        let systemMessages = result.messages.filter { $0.role == .system }
        XCTAssertEqual(systemMessages.count, 1)
        XCTAssertEqual(result.messages.first?.role, .system)
        XCTAssertNotEqual(result.messages.last?.role, .system)
    }

    func testLLMClientNormalizesAlternationAndLeadingGreeting() {
        let raw = [
            AssembledPromptMessage(role: .system, content: "系统A"),
            AssembledPromptMessage(role: .assistant, content: "角色开场白"),
            AssembledPromptMessage(role: .user, content: "你好"),
            AssembledPromptMessage(role: .user, content: "补充一句"),
            AssembledPromptMessage(role: .system, content: "中途指令"),
            AssembledPromptMessage(role: .assistant, content: "回复一"),
            AssembledPromptMessage(role: .assistant, content: "回复二")
        ]

        let normalized = LLMClient.normalizeMessages(raw, ensureLeadingUserTurn: true)
        XCTAssertTrue(normalized.systemPrompt.contains("系统A"))
        XCTAssertTrue(normalized.systemPrompt.contains("中途指令"))
        // Expected alternating roles: user([剧情开始]) -> assistant(开场白) -> user(合并) -> assistant(合并)
        XCTAssertEqual(normalized.dialogue.map(\.role), [.user, .assistant, .user, .assistant])
        XCTAssertTrue(normalized.dialogue[2].content.contains("你好") && normalized.dialogue[2].content.contains("补充一句"))
        XCTAssertTrue(normalized.dialogue[3].content.contains("回复一") && normalized.dialogue[3].content.contains("回复二"))
    }

    func testContextTokensOverrideTakesEffect() {
        let ws = SampleDataFactory.makeInitialWorkspace()
        let session = ChatSession(
            title: "128K测试",
            characterIds: [ws.characters[0].id],
            messages: [ChatMessage(role: .user, senderName: "旅人", content: "测试")],
            maxContextTokensOverride: 131072
        )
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
        XCTAssertEqual(result.effectiveContextLimit, 131072)
    }
}
