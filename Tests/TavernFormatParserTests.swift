import XCTest
@testable import PrivateDomain

final class TavernFormatParserTests: XCTestCase {

    func testParseCCv1JSONCharacterCard() throws {
        let json = """
        {
          "name": "艾琳",
          "description": "图书馆守夜人",
          "personality": "冷静细腻",
          "scenario": "雨夜旧书馆",
          "first_mes": "欢迎来到古籍区，{{user}}。",
          "mes_example": "<START>\\n{{user}}: 你好\\n{{char}}: 请保持安静。"
        }
        """
        let payload = try TavernFormatParser.parseFile(data: Data(json.utf8), fileName: "erin.json")
        guard case .character(let parsed) = payload else {
            return XCTFail("Expected character payload")
        }
        XCTAssertEqual(parsed.character.name, "艾琳")
        XCTAssertEqual(parsed.character.sourceSpec, .v1)
        XCTAssertEqual(parsed.character.firstMessage, "欢迎来到古籍区，{{user}}。")
    }

    func testParseCCv2JSONWithEmbeddedLorebook() throws {
        let json = """
        {
          "spec": "chara_card_v2",
          "spec_version": "2.0",
          "data": {
            "name": "林昼",
            "description": "钟表匠",
            "personality": "严谨",
            "scenario": "雾港",
            "first_mes": "你的怀表停了。",
            "alternate_greetings": ["又见面了，{{user}}。"],
            "tags": ["蒸汽朋克", "悬疑"],
            "character_book": {
              "name": "钟表设定",
              "entries": [
                {
                  "keys": ["怀表", "齿轮"],
                  "content": "银色怀表可以倒流三秒时间。",
                  "enabled": true,
                  "position": "after_char"
                }
              ]
            }
          }
        }
        """
        let payload = try TavernFormatParser.parseFile(data: Data(json.utf8), fileName: "linzhou.json")
        guard case .character(let parsed) = payload else {
            return XCTFail("Expected character payload")
        }
        XCTAssertEqual(parsed.character.sourceSpec, .v2)
        XCTAssertEqual(parsed.character.alternateGreetings.count, 1)
        XCTAssertEqual(parsed.character.tags, ["蒸汽朋克", "悬疑"])
        XCTAssertEqual(parsed.embeddedLorebook?.entries.count, 1)
        XCTAssertEqual(parsed.embeddedLorebook?.entries.first?.position, .afterChar)
    }

    func testExportAndImportCharacterPNGRoundTrip() throws {
        let card = CharacterCard(
            name: "苏晚晴",
            nickname: "晚晴",
            description: "星灯酒馆女主人",
            personality: "温柔从容",
            scenario: "深秋雨夜",
            firstMessage: "进来避雨吧，{{user}}。",
            alternateGreetings: ["打烊前最后一杯。"],
            tags: ["酒馆", "奇幻"]
        )
        let lore = Lorebook(
            name: "星灯设定",
            entries: [LorebookEntry(comment: "规则", keys: ["酒馆"], content: "禁止动武", isConstant: true)]
        )

        let pngData = try TavernFormatParser.exportCharacterPNG(card, avatarPNGData: nil, embeddedLorebook: lore)
        XCTAssertTrue(PNGChunkCodec.isPNG(pngData))

        let extracted = try PNGChunkCodec.extractCharacterJSON(from: pngData)
        XCTAssertEqual(extracted.chunkKey, "ccv3")

        let payload = try TavernFormatParser.parseFile(data: pngData, fileName: "suwanqing.png")
        guard case .character(let imported) = payload else {
            return XCTFail("Expected character from PNG")
        }
        XCTAssertEqual(imported.character.name, "苏晚晴")
        XCTAssertEqual(imported.character.sourceSpec, .v3)
        XCTAssertEqual(imported.character.alternateGreetings, ["打烊前最后一杯。"])
        XCTAssertEqual(imported.embeddedLorebook?.entries.count, 1)
        XCTAssertNotNil(imported.avatarData)
    }

    func testPlainPNGWithoutChunkThrowsClearError() {
        let plainPNG = PNGChunkCodec.makePlaceholderAvatarPNG(title: "空")
        XCTAssertThrowsError(try TavernFormatParser.parseFile(data: plainPNG, fileName: "plain.png")) { error in
            XCTAssertTrue(error.localizedDescription.contains("未包含角色卡文本块"))
        }
    }

    func testExportAndImportCharXArchiveRoundTrip() throws {
        let card = CharacterCard(
            name: "陆沉舟",
            description: "古籍修复师",
            firstMessage: "你听见第十三声钟响了吗？",
            tags: ["悬疑"]
        )
        let charxData = try TavernFormatParser.exportCharacterCharX(card, avatarPNGData: nil, embeddedLorebook: nil)

        let payload = try TavernFormatParser.parseFile(data: charxData, fileName: "luchenzhou.charx")
        guard case .character(let imported) = payload else {
            return XCTFail("Expected character from CHARX")
        }
        XCTAssertEqual(imported.character.name, "陆沉舟")
        XCTAssertEqual(imported.character.sourceFormat, "charx")
        XCTAssertNotNil(imported.avatarData)
        XCTAssertEqual(imported.extraAssets.count, 1)
    }

    func testParseSillyTavernWorldInfoDictionaryJSON() throws {
        let json = """
        {
          "name": "雾港百科",
          "scan_depth": 8,
          "token_budget": 1000,
          "entries": {
            "0": {
              "uid": 0,
              "comment": "雾港",
              "key": ["雾港", "港口"],
              "content": "雾港终年被海雾笼罩。",
              "disable": false,
              "constant": false,
              "order": 50,
              "position": 0
            },
            "1": {
              "uid": 1,
              "comment": "禁令",
              "key": ["铁器"],
              "content": "城内禁用生铁武器。",
              "disable": true,
              "order": 80,
              "position": 1
            }
          }
        }
        """
        let payload = try TavernFormatParser.parseFile(data: Data(json.utf8), fileName: "world.json")
        guard case .lorebook(let book) = payload else {
            return XCTFail("Expected lorebook payload")
        }
        XCTAssertEqual(book.name, "雾港百科")
        XCTAssertEqual(book.scanDepth, 8)
        XCTAssertEqual(book.entries.count, 2)
        XCTAssertTrue(book.entries[0].isEnabled)
        XCTAssertFalse(book.entries[1].isEnabled)
        XCTAssertEqual(book.entries[1].position, .afterChar)
    }

    func testParseAndExportSillyTavernPresetJSON() throws {
        let json = """
        {
          "name": "深渊叙事预设",
          "temperature": 1.1,
          "top_p": 0.92,
          "openai_max_tokens": 2048,
          "openai_max_context": 32768,
          "prompts": [
            { "identifier": "main", "name": "主提示词", "role": "system", "content": "沉浸扮演 {{char}}", "enabled": true },
            { "identifier": "chatHistory", "name": "历史", "marker": true, "enabled": true },
            { "identifier": "jailbreak", "name": "强化", "role": "system", "content": "保持细腻文笔", "enabled": true }
          ],
          "prompt_order": [
            {
              "character_id": 100001,
              "order": [
                { "identifier": "main", "enabled": true },
                { "identifier": "chatHistory", "enabled": true },
                { "identifier": "jailbreak", "enabled": false }
              ]
            }
          ]
        }
        """
        let payload = try TavernFormatParser.parseFile(data: Data(json.utf8), fileName: "abyss_preset.json")
        guard case .preset(let preset) = payload else {
            return XCTFail("Expected preset payload")
        }
        XCTAssertEqual(preset.name, "深渊叙事预设")
        XCTAssertEqual(preset.temperature, 1.1, accuracy: 0.001)
        XCTAssertEqual(preset.maxResponseTokens, 2048)
        XCTAssertEqual(preset.maxContextTokens, 32768)
        XCTAssertEqual(preset.promptBlocks.count, 3)
        XCTAssertFalse(preset.promptBlocks[2].isEnabled)

        let reExported = try TavernFormatParser.exportPresetJSON(preset)
        let second = try TavernFormatParser.parseFile(data: reExported, fileName: "reexport.json")
        guard case .preset(let preset2) = second else {
            return XCTFail("Expected re-exported preset")
        }
        XCTAssertEqual(preset2.name, preset.name)
    }

    func testParseAndExportRegexScriptsJSON() throws {
        let json = """
        [
          {
            "scriptName": "清理系统标签",
            "findRegex": "/\\\\[SYS\\\\].*?\\\\[\\\\/SYS\\\\]/gs",
            "replaceString": "",
            "placement": [2],
            "disabled": false,
            "markdownOnly": true
          }
        ]
        """
        let payload = try TavernFormatParser.parseFile(data: Data(json.utf8), fileName: "regex.json")
        guard case .regexScripts(let scripts) = payload else {
            return XCTFail("Expected regex scripts")
        }
        XCTAssertEqual(scripts.count, 1)
        XCTAssertEqual(scripts[0].scriptName, "清理系统标签")
        XCTAssertTrue(scripts[0].markdownOnly)

        let exported = try TavernFormatParser.exportRegexJSON(scripts)
        let again = try TavernFormatParser.parseFile(data: exported, fileName: "regex_out.json")
        guard case .regexScripts(let scripts2) = again else {
            return XCTFail("Expected re-imported regex")
        }
        XCTAssertEqual(scripts2.count, 1)
    }

    func testExportAndImportChatJSONLRoundTrip() throws {
        let msg1 = ChatMessage(
            role: .assistant,
            senderName: "苏晚晴",
            content: "第一候选回复",
            swipes: ["第一候选回复", "第二候选回复"],
            currentSwipeIndex: 1,
            reasoning: "先观察对方神情"
        )
        let msg2 = ChatMessage(role: .user, senderName: "旅人", content: "来一杯热姜茶。")
        let session = ChatSession(title: "雨夜谈话", characterIds: [], messages: [msg1, msg2])

        let jsonl = try TavernFormatParser.exportChatJSONL(session: session, characterName: "苏晚晴", userName: "旅人")
        let payload = try TavernFormatParser.parseFile(data: jsonl, fileName: "chat.jsonl")
        guard case .chatHistory(let history) = payload else {
            return XCTFail("Expected chatHistory")
        }
        XCTAssertEqual(history.characterName, "苏晚晴")
        XCTAssertEqual(history.messages.count, 2)
        XCTAssertEqual(history.messages[0].swipes.count, 2)
        XCTAssertEqual(history.messages[0].currentSwipeIndex, 1)
        XCTAssertEqual(history.messages[0].reasoning, "先观察对方神情")
        XCTAssertEqual(history.messages[1].role, .user)
    }

    func testThemeAndBackupRoundTripSanitizesAPIKeyWhenRequested() throws {
        let theme = ChatTheme(name: "测试主题", backgroundHex: "#121212", fontSize: 17)
        let thmData = try TavernFormatParser.exportThemeTHM(theme)
        let thmPayload = try TavernFormatParser.parseFile(data: thmData, fileName: "custom.thm")
        guard case .theme(let importedTheme) = thmPayload else {
            return XCTFail("Expected theme payload")
        }
        XCTAssertEqual(importedTheme.name, "测试主题")
        XCTAssertEqual(importedTheme.fontSize, 17, accuracy: 0.01)

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let storage = StorageService(customRoot: tempDir)

        var ws = SampleDataFactory.makeInitialWorkspace()
        ws.apiConnections[0].apiKey = "sk-secret-123456"

        let strippedData = try storage.exportBackupData(workspace: ws, includeAPIKeys: false)
        let backupPayload = try TavernFormatParser.parseFile(data: strippedData, fileName: "backup.json")
        guard case .backup(let bundle) = backupPayload else {
            return XCTFail("Expected backup payload")
        }
        XCTAssertFalse(bundle.includesAPIKeys)
        XCTAssertEqual(bundle.workspace.apiConnections.first?.apiKey, "")
    }
}
