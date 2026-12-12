import Foundation

enum TavernImportError: LocalizedError {
    case unrecognizedFormat(String)
    case invalidJSON
    case emptyImport
    case invalidURL
    case networkFailure(String)

    var errorDescription: String? {
        switch self {
        case .unrecognizedFormat(let detail):
            return "无法识别的文件格式：\(detail)"
        case .invalidJSON:
            return "JSON 结构解析失败，请确认文件完整且编码为 UTF-8。"
        case .emptyImport:
            return "文件中没有找到可导入的有效内容。"
        case .invalidURL:
            return "请输入有效的 http/https 链接。"
        case .networkFailure(let detail):
            return "网络下载失败：\(detail)"
        }
    }
}

struct ParsedCharacterImport: Sendable {
    var character: CharacterCard
    var avatarData: Data?
    var extraAssets: [(name: String, ext: String, type: String, data: Data)]
    var embeddedLorebook: Lorebook?
}

struct ParsedChatHistoryImport: Sendable {
    var characterName: String?
    var userName: String?
    var messages: [ChatMessage]
}

enum TavernImportPayload: Sendable {
    case character(ParsedCharacterImport)
    case lorebook(Lorebook)
    case preset(ChatPreset)
    case regexScripts([RegexScript])
    case chatHistory(ParsedChatHistoryImport)
    case theme(ChatTheme)
    case backup(TavernBackupBundle)
}

enum TavernFormatParser {

    // MARK: - Unified File Entrypoint

    static func parseFile(data: Data, fileName: String) throws -> TavernImportPayload {
        let lowerName = fileName.lowercased()
        let baseName = (fileName as NSString).deletingPathExtension

        if lowerName.hasSuffix(".png") || PNGChunkCodec.isPNG(data) {
            let extracted = try PNGChunkCodec.extractCharacterJSON(from: data)
            var parsed = try parseCharacterCardJSON(
                extracted.jsonData,
                fallbackName: baseName,
                sourceFormat: "png(\(extracted.chunkKey))"
            )
            parsed.avatarData = data
            return .character(parsed)
        }

        if lowerName.hasSuffix(".charx") || lowerName.hasSuffix(".zip") || isZipMagic(data) {
            return try parseCharXArchive(data, fallbackName: baseName)
        }

        if lowerName.hasSuffix(".jsonl") {
            let history = try parseChatJSONL(data)
            return .chatHistory(history)
        }

        if lowerName.hasSuffix(".thm") {
            let theme = try parseThemeJSON(data, fallbackName: baseName)
            return .theme(theme)
        }

        // JSON or plain text JSON / JSONL sniffing
        if let text = String(data: data, encoding: .utf8) {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.contains("\n") && trimmed.hasPrefix("{") {
                let nonEmptyLines = trimmed
                    .components(separatedBy: .newlines)
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                if nonEmptyLines.count >= 2,
                   nonEmptyLines.prefix(2).allSatisfy({ $0.hasPrefix("{") && $0.hasSuffix("}") }) {
                    if let history = try? parseChatJSONL(data), !history.messages.isEmpty {
                        return .chatHistory(history)
                    }
                }
            }
        }

        return try parseJSONAutoDetect(data, fallbackName: baseName)
    }

    // MARK: - Auto-Detect JSON Category

    static func parseJSONAutoDetect(_ data: Data, fallbackName: String) throws -> TavernImportPayload {
        guard let raw = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
            throw TavernImportError.invalidJSON
        }

        if let array = raw as? [[String: Any]] {
            if let first = array.first {
                if first["findRegex"] != nil || first["find_regex"] != nil {
                    let scripts = parseRegexArray(array)
                    guard !scripts.isEmpty else { throw TavernImportError.emptyImport }
                    return .regexScripts(scripts)
                }
                if first["mes"] != nil || first["content"] != nil || first["swipes"] != nil {
                    let messages = parseMessageDictionaries(array)
                    guard !messages.isEmpty else { throw TavernImportError.emptyImport }
                    return .chatHistory(ParsedChatHistoryImport(characterName: nil, userName: nil, messages: messages))
                }
                if first["keys"] != nil || first["key"] != nil {
                    let entries = array.compactMap(parseLorebookEntry(from:))
                    let lb = Lorebook(name: fallbackName.isEmpty ? "导入世界书" : fallbackName, entries: entries)
                    return .lorebook(lb)
                }
            }
            throw TavernImportError.unrecognizedFormat("无法识别的 JSON 数组内容")
        }

        guard let dict = raw as? [String: Any] else {
            throw TavernImportError.invalidJSON
        }

        // 1. Full backup bundle
        if let fmt = dict["format"] as? String, fmt.hasPrefix("privatedomain_backup") {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            if let bundle = try? decoder.decode(TavernBackupBundle.self, from: data) {
                return .backup(bundle)
            }
            let fallbackDecoder = JSONDecoder()
            if let bundle = try? fallbackDecoder.decode(TavernBackupBundle.self, from: data) {
                return .backup(bundle)
            }
        }

        // 2. Theme JSON (.thm / exported theme)
        if dict["backgroundHex"] != nil || dict["userBubbleHex"] != nil || dict["bubbleCornerRadius"] != nil {
            let theme = try parseThemeJSON(data, fallbackName: fallbackName)
            return .theme(theme)
        }

        // 3. Regex script (single object or wrapper)
        if dict["findRegex"] != nil || dict["find_regex"] != nil {
            if let script = parseRegexDict(dict) {
                return .regexScripts([script])
            }
        }
        if let wrappedRegex = dict["regex_scripts"] as? [[String: Any]] {
            let scripts = parseRegexArray(wrappedRegex)
            if !scripts.isEmpty {
                return .regexScripts(scripts)
            }
        }

        // 4. Character Card (CCv3 / CCv2 / CCv1 / Pygmalion)
        if isCharacterCardDict(dict) {
            let parsed = try parseCharacterCardDict(dict, fallbackName: fallbackName, sourceFormat: "json")
            return .character(parsed)
        }

        // 5. Lorebook / World Info (SillyTavern entries dict or array)
        if dict["entries"] != nil {
            let lorebook = try parseLorebookDict(dict, fallbackName: fallbackName)
            return .lorebook(lorebook)
        }

        // 6. Preset (SillyTavern / Tavo Chat Completion Preset)
        if isPresetDict(dict) {
            let preset = parsePresetDict(dict, fallbackName: fallbackName)
            return .preset(preset)
        }

        // 7. Chat history JSON wrapper
        if let msgs = dict["messages"] as? [[String: Any]] {
            let parsedMsgs = parseMessageDictionaries(msgs)
            if !parsedMsgs.isEmpty {
                return .chatHistory(ParsedChatHistoryImport(
                    characterName: stringValue(dict["character_name"] ?? dict["title"]),
                    userName: stringValue(dict["user_name"]),
                    messages: parsedMsgs
                ))
            }
        }

        throw TavernImportError.unrecognizedFormat("不支持的 JSON 字段结构（请导入角色卡、世界书、预设、正则、主题、聊天记录或备份文件）")
    }

    // MARK: - Character Card Parsing (CCv1 / CCv2 / CCv3)

    static func parseCharacterCardJSON(_ data: Data, fallbackName: String, sourceFormat: String) throws -> ParsedCharacterImport {
        guard let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw TavernImportError.invalidJSON
        }
        return try parseCharacterCardDict(dict, fallbackName: fallbackName, sourceFormat: sourceFormat)
    }

    static func parseCharacterCardDict(_ root: [String: Any], fallbackName: String, sourceFormat: String) throws -> ParsedCharacterImport {
        let specString = (root["spec"] as? String)?.lowercased() ?? ""
        let specVersion: CharacterCardSpecVersion
        let payload: [String: Any]

        if let dataObj = root["data"] as? [String: Any] {
            payload = dataObj
            if specString.contains("v3") {
                specVersion = .v3
            } else {
                specVersion = .v2
            }
        } else {
            payload = root
            specVersion = .v1
        }

        let name = firstNonEmpty(
            stringValue(payload["name"]),
            stringValue(payload["char_name"]),
            stringValue(root["name"]),
            fallbackName
        ) ?? "未命名角色"

        let nickname = stringValue(payload["nickname"]) ?? ""
        let description = firstNonEmpty(
            stringValue(payload["description"]),
            stringValue(payload["char_persona"])
        ) ?? ""
        let personality = stringValue(payload["personality"]) ?? ""
        let scenario = firstNonEmpty(
            stringValue(payload["scenario"]),
            stringValue(payload["world_scenario"])
        ) ?? ""
        let firstMessage = firstNonEmpty(
            stringValue(payload["first_mes"]),
            stringValue(payload["char_greeting"]),
            stringValue(payload["greeting"])
        ) ?? ""
        let alternateGreetings = stringArray(payload["alternate_greetings"])
        let messageExample = firstNonEmpty(
            stringValue(payload["mes_example"]),
            stringValue(payload["example_dialogue"])
        ) ?? ""
        let systemPrompt = stringValue(payload["system_prompt"]) ?? ""
        let postHistory = stringValue(payload["post_history_instructions"]) ?? ""
        let creatorNotes = stringValue(payload["creator_notes"]) ?? ""
        let creator = stringValue(payload["creator"]) ?? ""
        let charVersion = stringValue(payload["character_version"]) ?? "1.0"
        let tags = stringArray(payload["tags"])

        var embeddedLorebook: Lorebook?
        if let bookDict = payload["character_book"] as? [String: Any] {
            let lbName = firstNonEmpty(stringValue(bookDict["name"]), "\(name) · 专属世界书") ?? "\(name) 世界书"
            if let parsedBook = try? parseLorebookDict(bookDict, fallbackName: lbName), !parsedBook.entries.isEmpty {
                embeddedLorebook = parsedBook
            }
        }

        let card = CharacterCard(
            name: name,
            nickname: nickname,
            description: description,
            personality: personality,
            scenario: scenario,
            firstMessage: firstMessage,
            alternateGreetings: alternateGreetings,
            messageExample: messageExample,
            systemPrompt: systemPrompt,
            postHistoryInstructions: postHistory,
            creatorNotes: creatorNotes,
            creator: creator,
            characterVersion: charVersion,
            tags: tags,
            embeddedLorebookId: embeddedLorebook?.id,
            sourceSpec: specVersion,
            sourceFormat: sourceFormat
        )

        return ParsedCharacterImport(
            character: card,
            avatarData: nil,
            extraAssets: [],
            embeddedLorebook: embeddedLorebook
        )
    }

    // MARK: - CHARX (CCv3 ZIP Bundle)

    static func parseCharXArchive(_ data: Data, fallbackName: String) throws -> TavernImportPayload {
        let entries = try ZipArchiveCodec.extractEntries(from: data)
        guard !entries.isEmpty else {
            throw TavernImportError.emptyImport
        }

        // Locate card.json (standard CCv3 CHARX) or any character JSON
        let cardEntry = entries.first(where: { $0.path.lowercased() == "card.json" })
            ?? entries.first(where: { $0.path.lowercased().hasSuffix("/card.json") })
            ?? entries.first(where: { $0.path.lowercased().hasSuffix(".json") && !$0.path.lowercased().contains("meta") })

        guard let cardFile = cardEntry else {
            throw TavernImportError.unrecognizedFormat("CHARX 压缩包中缺少 card.json")
        }

        var parsed = try parseCharacterCardJSON(cardFile.data, fallbackName: fallbackName, sourceFormat: "charx")

        // Inspect CCv3 assets table if present to pick main icon/avatar
        var preferredAvatarPath: String?
        if let rootDict = try? JSONSerialization.jsonObject(with: cardFile.data) as? [String: Any],
           let dataObj = rootDict["data"] as? [String: Any],
           let assets = dataObj["assets"] as? [[String: Any]] {
            for asset in assets {
                let type = (asset["type"] as? String)?.lowercased() ?? ""
                let name = (asset["name"] as? String)?.lowercased() ?? ""
                let uri = (asset["uri"] as? String) ?? ""
                if uri.hasPrefix("embeded://") || uri.hasPrefix("embedded://") {
                    let cleanPath = uri
                        .replacingOccurrences(of: "embeded://", with: "")
                        .replacingOccurrences(of: "embedded://", with: "")
                    if type == "icon" && (name == "main" || preferredAvatarPath == nil) {
                        preferredAvatarPath = cleanPath
                    }
                }
            }
        }

        let imageExts: Set<String> = ["png", "jpg", "jpeg", "webp"]
        var extraAssets: [(name: String, ext: String, type: String, data: Data)] = []

        for entry in entries {
            let ext = (entry.path as NSString).pathExtension.lowercased()
            guard imageExts.contains(ext) else { continue }
            let fileBase = ((entry.path as NSString).lastPathComponent as NSString).deletingPathExtension

            if let preferred = preferredAvatarPath,
               entry.path.lowercased() == preferred.lowercased() || entry.path.lowercased().hasSuffix(preferred.lowercased()) {
                parsed.avatarData = entry.data
            } else if parsed.avatarData == nil && (entry.path.lowercased().contains("icon") || entry.path.lowercased().contains("main") || entry.path.lowercased().contains("avatar")) {
                parsed.avatarData = entry.data
            }

            let assetType = entry.path.lowercased().contains("background") ? "background" : "asset"
            extraAssets.append((name: fileBase, ext: ext, type: assetType, data: entry.data))
        }

        if parsed.avatarData == nil, let firstImg = extraAssets.first {
            parsed.avatarData = firstImg.data
        }
        parsed.extraAssets = extraAssets

        return .character(parsed)
    }

    // MARK: - Lorebook (SillyTavern World Info / Character Book)

    static func parseLorebookDict(_ dict: [String: Any], fallbackName: String) throws -> Lorebook {
        let name = firstNonEmpty(stringValue(dict["name"]), fallbackName) ?? "未命名世界书"
        let description = stringValue(dict["description"]) ?? ""
        let scanDepth = intValue(dict["scan_depth"]) ?? 6
        let tokenBudget = intValue(dict["token_budget"]) ?? 1500
        let recursive = boolValue(dict["recursive_scanning"]) ?? true

        var rawEntryList: [[String: Any]] = []
        if let arr = dict["entries"] as? [[String: Any]] {
            rawEntryList = arr
        } else if let map = dict["entries"] as? [String: Any] {
            let sortedKeys = map.keys.sorted { (Int($0) ?? Int.max) < (Int($1) ?? Int.max) }
            for key in sortedKeys {
                if let entryDict = map[key] as? [String: Any] {
                    rawEntryList.append(entryDict)
                }
            }
        }

        let entries = rawEntryList.compactMap(parseLorebookEntry(from:))
        return Lorebook(
            name: name,
            description: description,
            scanDepth: scanDepth,
            tokenBudget: tokenBudget,
            recursiveScanning: recursive,
            entries: entries
        )
    }

    private static func parseLorebookEntry(from dict: [String: Any]) -> LorebookEntry? {
        let content = stringValue(dict["content"]) ?? ""
        let keys = stringArray(dict["keys"] ?? dict["key"])
        let secondaryKeys = stringArray(dict["secondary_keys"] ?? dict["keysecondary"])
        if content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && keys.isEmpty {
            return nil
        }

        let comment = firstNonEmpty(stringValue(dict["comment"]), stringValue(dict["name"])) ?? ""
        let enabled: Bool
        if let e = boolValue(dict["enabled"]) {
            enabled = e
        } else if let d = boolValue(dict["disable"]) {
            enabled = !d
        } else {
            enabled = true
        }

        let constant = boolValue(dict["constant"]) ?? false
        let selective = boolValue(dict["selective"]) ?? false
        let caseSensitive = boolValue(dict["case_sensitive"] ?? dict["caseSensitive"]) ?? false
        let useRegex = boolValue(dict["use_regex"]) ?? false
        let order = intValue(dict["insertion_order"] ?? dict["order"]) ?? 100
        let depth = intValue(dict["depth"]) ?? 4
        let priority = intValue(dict["priority"]) ?? 10
        let probability = intValue(dict["probability"]) ?? 100

        let position: LorebookPosition
        if let posStr = stringValue(dict["position"])?.lowercased() {
            switch posStr {
            case "after_char", "afterchar", "1": position = .afterChar
            case "at_depth", "4": position = .atDepth
            default: position = .beforeChar
            }
        } else if let posInt = intValue(dict["position"]) {
            switch posInt {
            case 1: position = .afterChar
            case 4: position = .atDepth
            default: position = .beforeChar
            }
        } else {
            position = .beforeChar
        }

        return LorebookEntry(
            comment: comment,
            keys: keys,
            secondaryKeys: secondaryKeys,
            content: content,
            isEnabled: enabled,
            isConstant: constant,
            isSelective: selective,
            caseSensitive: caseSensitive,
            useRegex: useRegex,
            insertionOrder: order,
            position: position,
            depth: depth,
            priority: priority,
            probability: probability
        )
    }

    // MARK: - Preset (SillyTavern / Tavo Chat Completion Preset)

    static func parsePresetDict(_ dict: [String: Any], fallbackName: String) -> ChatPreset {
        let name = firstNonEmpty(stringValue(dict["name"]), fallbackName) ?? "导入预设"
        let temp = doubleValue(dict["temperature"]) ?? 0.85
        let topP = doubleValue(dict["top_p"]) ?? 0.95
        let topK = intValue(dict["top_k"]) ?? 40
        let freqPen = doubleValue(dict["frequency_penalty"]) ?? 0.0
        let presPen = doubleValue(dict["presence_penalty"]) ?? 0.0
        let maxResp = intValue(dict["openai_max_tokens"] ?? dict["max_tokens"] ?? dict["maxResponseTokens"]) ?? 1200
        let maxCtx = intValue(dict["openai_max_context"] ?? dict["max_context"] ?? dict["maxContextTokens"]) ?? 16384
        let stream = boolValue(dict["stream_openai"] ?? dict["streamResponse"]) ?? true

        var blocks: [PromptBlock] = []

        if let rawPrompts = dict["prompts"] as? [[String: Any]] {
            var mapById: [String: PromptBlock] = [:]
            var orderedFallback: [PromptBlock] = []

            for item in rawPrompts {
                let identifier = stringValue(item["identifier"]) ?? UUID().uuidString
                let blockName = stringValue(item["name"]) ?? identifier
                let roleStr = (stringValue(item["role"]) ?? "system").lowercased()
                let role: PromptBlockRole = (roleStr == "user") ? .user : (roleStr == "assistant" ? .assistant : .system)
                let content = stringValue(item["content"]) ?? ""
                let enabled = boolValue(item["enabled"]) ?? true
                let depth = intValue(item["injection_depth"])
                let kind = mapPromptKind(identifier: identifier, isMarker: boolValue(item["marker"]) ?? false)

                let block = PromptBlock(
                    identifier: identifier,
                    name: blockName,
                    kind: kind,
                    role: role,
                    content: content,
                    isEnabled: enabled,
                    injectionDepth: depth
                )
                mapById[identifier] = block
                orderedFallback.append(block)
            }

            // Apply SillyTavern prompt_order if present
            if let promptOrders = dict["prompt_order"] as? [[String: Any]] {
                let targetOrderList: [[String: Any]]? = promptOrders.last(where: { ($0["character_id"] as? Int) == 100001 })?["order"] as? [[String: Any]]
                    ?? promptOrders.first?["order"] as? [[String: Any]]

                if let orderItems = targetOrderList {
                    for entry in orderItems {
                        guard let id = stringValue(entry["identifier"]), var block = mapById[id] else { continue }
                        if let enabled = boolValue(entry["enabled"]) {
                            block.isEnabled = enabled
                        }
                        blocks.append(block)
                    }
                }
            }

            if blocks.isEmpty {
                blocks = orderedFallback
            }
        } else if let directBlocks = dict["promptBlocks"] as? [[String: Any]] {
            if let encoded = try? JSONSerialization.data(withJSONObject: directBlocks),
               let decoded = try? JSONDecoder().decode([PromptBlock].self, from: encoded) {
                blocks = decoded
            }
        } else {
            let mainPrompt = firstNonEmpty(
                stringValue(dict["main_prompt"]),
                stringValue(dict["system_prompt"])
            )
            let jbPrompt = firstNonEmpty(
                stringValue(dict["jailbreak_prompt"]),
                stringValue(dict["post_history_instructions"])
            )
            blocks = ChatPreset.defaultBlocks(
                mainPrompt: mainPrompt ?? ChatPreset.defaultBlocks()[0].content,
                postHistory: jbPrompt ?? ChatPreset.defaultBlocks().last!.content
            )
        }

        // Ensure chatHistory marker exists so dialogue is never dropped
        if !blocks.contains(where: { $0.kind == .chatHistory }) {
            blocks.append(PromptBlock(identifier: "chatHistory", name: "聊天记录", kind: .chatHistory, role: .system))
        }

        return ChatPreset(
            name: name,
            note: stringValue(dict["note"]) ?? "从 JSON 预设导入",
            temperature: temp,
            topP: topP,
            topK: topK,
            frequencyPenalty: freqPen,
            presencePenalty: presPen,
            maxResponseTokens: maxResp,
            maxContextTokens: maxCtx,
            streamResponse: stream,
            promptBlocks: blocks,
            isBuiltIn: false
        )
    }

    private static func mapPromptKind(identifier: String, isMarker: Bool) -> PromptBlockKind {
        let lower = identifier.lowercased()
        switch lower {
        case "main", "main_prompt": return .mainSystem
        case "worldinfobefore": return .worldInfoBefore
        case "worldinfoafter": return .worldInfoAfter
        case "personadescription": return .persona
        case "chardescription": return .charDescription
        case "charpersonality": return .charPersonality
        case "scenario": return .scenario
        case "dialogueexamples": return .dialogueExamples
        case "chathistory": return .chatHistory
        case "jailbreak", "nsfw", "post_history_instructions": return .postHistoryInstructions
        case "memorysummary": return .memorySummary
        default:
            return isMarker ? .custom : .custom
        }
    }

    // MARK: - Regex Scripts (SillyTavern / Tavo)

    static func parseRegexArray(_ list: [[String: Any]]) -> [RegexScript] {
        list.compactMap(parseRegexDict(_:))
    }

    static func parseRegexDict(_ dict: [String: Any]) -> RegexScript? {
        guard let pattern = firstNonEmpty(stringValue(dict["findRegex"]), stringValue(dict["find_regex"])) else {
            return nil
        }
        let name = firstNonEmpty(stringValue(dict["scriptName"]), stringValue(dict["name"])) ?? "导入正则"
        let replace = firstNonEmpty(stringValue(dict["replaceString"]), stringValue(dict["replace_string"])) ?? ""
        let trims = stringArray(dict["trimStrings"] ?? dict["trim_strings"])
        let disabled = boolValue(dict["disabled"]) ?? false
        let markdownOnly = boolValue(dict["markdownOnly"] ?? dict["markdown_only"]) ?? false
        let promptOnly = boolValue(dict["promptOnly"] ?? dict["prompt_only"]) ?? false
        let runOnEdit = boolValue(dict["runOnEdit"] ?? dict["run_on_edit"]) ?? true
        let minDepth = intValue(dict["minDepth"] ?? dict["min_depth"])
        let maxDepth = intValue(dict["maxDepth"] ?? dict["max_depth"])

        var placements: [RegexPlacement] = []
        if let rawInts = dict["placement"] as? [Int] {
            placements = rawInts.compactMap { RegexPlacement(rawValue: $0) }
        } else if let rawNums = dict["placement"] as? [NSNumber] {
            placements = rawNums.compactMap { RegexPlacement(rawValue: $0.intValue) }
        }
        if placements.isEmpty {
            placements = [.aiOutput]
        }

        return RegexScript(
            scriptName: name,
            findRegex: pattern,
            replaceString: replace,
            trimStrings: trims,
            placement: placements,
            disabled: disabled,
            markdownOnly: markdownOnly,
            promptOnly: promptOnly,
            runOnEdit: runOnEdit,
            minDepth: minDepth,
            maxDepth: maxDepth
        )
    }

    // MARK: - Chat History (.jsonl / .json)

    static func parseChatJSONL(_ data: Data) throws -> ParsedChatHistoryImport {
        guard let text = String(data: data, encoding: .utf8) else {
            throw TavernImportError.invalidJSON
        }
        let lines = text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        var characterName: String?
        var userName: String?
        var dicts: [[String: Any]] = []

        for (index, line) in lines.enumerated() {
            guard let lineData = line.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any] else {
                continue
            }
            // First line in ST JSONL is typically chat metadata header
            if index == 0 && obj["mes"] == nil && obj["content"] == nil && (obj["character_name"] != nil || obj["user_name"] != nil || obj["chat_metadata"] != nil) {
                characterName = stringValue(obj["character_name"])
                userName = stringValue(obj["user_name"])
                continue
            }
            dicts.append(obj)
        }

        let messages = parseMessageDictionaries(dicts)
        guard !messages.isEmpty else {
            throw TavernImportError.emptyImport
        }

        return ParsedChatHistoryImport(characterName: characterName, userName: userName, messages: messages)
    }

    private static func parseMessageDictionaries(_ dicts: [[String: Any]]) -> [ChatMessage] {
        var result: [ChatMessage] = []
        for item in dicts {
            let isSystem = boolValue(item["is_system"]) ?? ((stringValue(item["role"])?.lowercased()) == "system")
            let isUser = boolValue(item["is_user"]) ?? ((stringValue(item["role"])?.lowercased()) == "user")
            let role: MessageRole = isSystem ? .system : (isUser ? .user : .assistant)
            let sender = firstNonEmpty(stringValue(item["name"]), stringValue(item["senderName"])) ?? (isUser ? "旅人" : "角色")
            let content = firstNonEmpty(stringValue(item["mes"]), stringValue(item["content"])) ?? ""
            let swipes = stringArray(item["swipes"])
            let swipeId = intValue(item["swipe_id"] ?? item["currentSwipeIndex"]) ?? 0

            var reasoning = ""
            if let extra = item["extra"] as? [String: Any], let r = stringValue(extra["reasoning"]) {
                reasoning = r
            }

            if content.isEmpty && swipes.isEmpty {
                continue
            }

            let resolvedSwipes = swipes.isEmpty ? [content] : swipes
            result.append(ChatMessage(
                role: role,
                senderName: sender,
                content: content,
                swipes: resolvedSwipes,
                currentSwipeIndex: swipeId,
                reasoning: reasoning
            ))
        }
        return result
    }

    // MARK: - Theme (.thm / JSON)

    static func parseThemeJSON(_ data: Data, fallbackName: String) throws -> ChatTheme {
        let decoder = JSONDecoder()
        if var decoded = try? decoder.decode(ChatTheme.self, from: data) {
            decoded.id = UUID()
            decoded.isBuiltIn = false
            if decoded.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                decoded.name = fallbackName.isEmpty ? "导入主题" : fallbackName
            }
            return decoded
        }
        throw TavernImportError.unrecognizedFormat("无法解析主题 .thm 文件")
    }

    // MARK: - URL Character Import

    static func importFromURL(_ urlString: String) async throws -> TavernImportPayload {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(), (scheme == "http" || scheme == "https") else {
            throw TavernImportError.invalidURL
        }

        // Support direct Chub.ai character page links by resolving their public card endpoint
        var candidateURLs: [URL] = []
        if let host = url.host?.lowercased(), host.contains("chub.ai"), url.path.contains("/characters/") {
            let parts = url.path.split(separator: "/").map(String.init)
            if let idx = parts.firstIndex(of: "characters"), idx + 2 < parts.count {
                let creator = parts[idx + 1]
                let slug = parts[idx + 2]
                if let apiURL = URL(string: "https://api.chub.ai/api/characters/\(creator)/\(slug)?full=true") {
                    candidateURLs.append(apiURL)
                }
                if let pngURL = URL(string: "https://avatars.charhub.io/avatars/\(creator)/\(slug)/chara_card_v2.png") {
                    candidateURLs.append(pngURL)
                }
            }
        }
        candidateURLs.append(url)

        var lastError: Error = TavernImportError.networkFailure("未能获取有效角色卡数据")
        for target in candidateURLs {
            do {
                var request = URLRequest(url: target)
                request.timeoutInterval = 25
                request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
                let (data, response) = try await URLSession.shared.data(for: request)
                if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    lastError = TavernImportError.networkFailure("HTTP \(http.statusCode)")
                    continue
                }

                // Chub JSON API wraps card inside `node.definition`
                if let jsonObj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let node = jsonObj["node"] as? [String: Any],
                   let def = node["definition"] as? [String: Any] {
                    var parsed = try parseCharacterCardDict(def, fallbackName: stringValue(node["name"]) ?? "Chub角色", sourceFormat: "url(chub)")
                    if let avatarStr = stringValue(node["avatar_url"]), let avatarURL = URL(string: avatarStr),
                       let (imgData, _) = try? await URLSession.shared.data(from: avatarURL) {
                        parsed.avatarData = imgData
                    }
                    return .character(parsed)
                }

                let fileName = target.lastPathComponent.isEmpty ? "downloaded_card.json" : target.lastPathComponent
                return try parseFile(data: data, fileName: fileName)
            } catch {
                lastError = error
            }
        }

        throw lastError
    }

    // MARK: - Exporters (CCv2/CCv3 PNG / JSON / CHARX / Lorebook / Preset / Regex / JSONL / THM)

    static func exportCharacterJSONData(_ card: CharacterCard, embeddedLorebook: Lorebook?, asV3: Bool = true) throws -> Data {
        var dataSection: [String: Any] = [
            "name": card.name,
            "nickname": card.nickname,
            "description": card.description,
            "personality": card.personality,
            "scenario": card.scenario,
            "first_mes": card.firstMessage,
            "mes_example": card.messageExample,
            "creator_notes": card.creatorNotes,
            "system_prompt": card.systemPrompt,
            "post_history_instructions": card.postHistoryInstructions,
            "alternate_greetings": card.alternateGreetings,
            "tags": card.tags,
            "creator": card.creator,
            "character_version": card.characterVersion,
            "extensions": [String: Any]()
        ]

        if let lorebook = embeddedLorebook {
            dataSection["character_book"] = lorebookToDictionary(lorebook)
        }

        var root: [String: Any] = [
            "spec": asV3 ? "chara_card_v3" : "chara_card_v2",
            "spec_version": asV3 ? "3.0" : "2.0",
            "name": card.name,
            "description": card.description,
            "personality": card.personality,
            "scenario": card.scenario,
            "first_mes": card.firstMessage,
            "mes_example": card.messageExample,
            "data": dataSection
        ]
        if asV3 {
            root["data"] = dataSection
        }

        return try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
    }

    static func exportCharacterPNG(_ card: CharacterCard, avatarPNGData: Data?, embeddedLorebook: Lorebook?) throws -> Data {
        let basePNG: Data
        if let existing = avatarPNGData, PNGChunkCodec.isPNG(existing) {
            basePNG = existing
        } else {
            basePNG = PNGChunkCodec.makePlaceholderAvatarPNG(title: card.name)
        }
        let v2Data = try exportCharacterJSONData(card, embeddedLorebook: embeddedLorebook, asV3: false)
        let v3Data = try exportCharacterJSONData(card, embeddedLorebook: embeddedLorebook, asV3: true)
        return try PNGChunkCodec.embedCharacterJSON(into: basePNG, v2JSONData: v2Data, v3JSONData: v3Data)
    }

    static func exportCharacterCharX(_ card: CharacterCard, avatarPNGData: Data?, embeddedLorebook: Lorebook?) throws -> Data {
        let v3Data = try exportCharacterJSONData(card, embeddedLorebook: embeddedLorebook, asV3: true)
        var entries: [ZipEntry] = [ZipEntry(path: "card.json", data: v3Data)]
        let avatar = avatarPNGData ?? PNGChunkCodec.makePlaceholderAvatarPNG(title: card.name)
        entries.append(ZipEntry(path: "assets/icon/images/main.png", data: avatar))
        return ZipArchiveCodec.createArchive(entries: entries)
    }

    static func exportLorebookJSON(_ lorebook: Lorebook) throws -> Data {
        try JSONSerialization.data(withJSONObject: lorebookToDictionary(lorebook), options: [.prettyPrinted, .sortedKeys])
    }

    static func exportPresetJSON(_ preset: ChatPreset) throws -> Data {
        let prompts: [[String: Any]] = preset.promptBlocks.map { block in
            [
                "identifier": block.identifier,
                "name": block.name,
                "role": block.role.rawValue,
                "content": block.content,
                "enabled": block.isEnabled,
                "marker": block.kind.isDynamicMarker
            ]
        }
        let order: [[String: Any]] = preset.promptBlocks.map { block in
            [
                "identifier": block.identifier,
                "enabled": block.isEnabled
            ]
        }
        let payload: [String: Any] = [
            "name": preset.name,
            "note": preset.note,
            "temperature": preset.temperature,
            "top_p": preset.topP,
            "top_k": preset.topK,
            "frequency_penalty": preset.frequencyPenalty,
            "presence_penalty": preset.presencePenalty,
            "openai_max_tokens": preset.maxResponseTokens,
            "openai_max_context": preset.maxContextTokens,
            "stream_openai": preset.streamResponse,
            "prompts": prompts,
            "prompt_order": [
                ["character_id": 100001, "order": order]
            ]
        ]
        return try JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys])
    }

    static func exportRegexJSON(_ scripts: [RegexScript]) throws -> Data {
        let list: [[String: Any]] = scripts.map { s in
            [
                "id": s.id.uuidString,
                "scriptName": s.scriptName,
                "findRegex": s.findRegex,
                "replaceString": s.replaceString,
                "trimStrings": s.trimStrings,
                "placement": s.placement.map { $0.rawValue },
                "disabled": s.disabled,
                "markdownOnly": s.markdownOnly,
                "promptOnly": s.promptOnly,
                "runOnEdit": s.runOnEdit
            ]
        }
        return try JSONSerialization.data(withJSONObject: list, options: [.prettyPrinted, .sortedKeys])
    }

    static func exportChatJSONL(session: ChatSession, characterName: String, userName: String) throws -> Data {
        var lines: [String] = []
        let formatter = ISO8601DateFormatter()

        let header: [String: Any] = [
            "user_name": userName,
            "character_name": characterName,
            "create_date": formatter.string(from: session.createdAt),
            "chat_metadata": [
                "title": session.title,
                "app": "PrivateDomain"
            ]
        ]
        if let headerData = try? JSONSerialization.data(withJSONObject: header),
           let headerStr = String(data: headerData, encoding: .utf8) {
            lines.append(headerStr)
        }

        for msg in session.activeBranchMessages() {
            let item: [String: Any] = [
                "name": msg.senderName,
                "is_user": msg.role == .user,
                "is_system": msg.role == .system,
                "send_date": formatter.string(from: msg.createdAt),
                "mes": msg.content,
                "swipes": msg.swipes,
                "swipe_id": msg.currentSwipeIndex,
                "extra": [
                    "reasoning": msg.reasoning,
                    "private_thought": msg.privateThought,
                    "scene_id": msg.sceneId
                ]
            ]
            if let lineData = try? JSONSerialization.data(withJSONObject: item),
               let lineStr = String(data: lineData, encoding: .utf8) {
                lines.append(lineStr)
            }
        }

        return Data(lines.joined(separator: "\n").utf8)
    }

    static func exportThemeTHM(_ theme: ChatTheme) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(theme)
    }

    // MARK: - Internal Helpers

    private static func lorebookToDictionary(_ lorebook: Lorebook) -> [String: Any] {
        var entriesDict: [String: Any] = [:]
        for (idx, entry) in lorebook.entries.enumerated() {
            entriesDict[String(idx)] = [
                "uid": idx,
                "comment": entry.comment,
                "key": entry.keys,
                "keys": entry.keys,
                "keysecondary": entry.secondaryKeys,
                "secondary_keys": entry.secondaryKeys,
                "content": entry.content,
                "enabled": entry.isEnabled,
                "disable": !entry.isEnabled,
                "constant": entry.isConstant,
                "selective": entry.isSelective,
                "case_sensitive": entry.caseSensitive,
                "use_regex": entry.useRegex,
                "insertion_order": entry.insertionOrder,
                "order": entry.insertionOrder,
                "position": entry.position.rawValue,
                "depth": entry.depth,
                "priority": entry.priority,
                "probability": entry.probability
            ]
        }
        return [
            "name": lorebook.name,
            "description": lorebook.description,
            "scan_depth": lorebook.scanDepth,
            "token_budget": lorebook.tokenBudget,
            "recursive_scanning": lorebook.recursiveScanning,
            "entries": entriesDict
        ]
    }

    private static func isZipMagic(_ data: Data) -> Bool {
        guard data.count >= 4 else { return false }
        return data[0] == 0x50 && data[1] == 0x4B && (data[2] == 0x03 || data[2] == 0x05)
    }

    private static func isCharacterCardDict(_ dict: [String: Any]) -> Bool {
        if let spec = dict["spec"] as? String, spec.lowercased().contains("chara_card") {
            return true
        }
        if let dataObj = dict["data"] as? [String: Any],
           (dataObj["first_mes"] != nil || dataObj["description"] != nil || dataObj["mes_example"] != nil) {
            return true
        }
        if dict["first_mes"] != nil || dict["char_persona"] != nil || dict["char_greeting"] != nil || dict["mes_example"] != nil {
            return true
        }
        return false
    }

    private static func isPresetDict(_ dict: [String: Any]) -> Bool {
        dict["prompts"] != nil
            || dict["prompt_order"] != nil
            || dict["promptBlocks"] != nil
            || dict["openai_max_tokens"] != nil
            || (dict["temperature"] != nil && (dict["top_p"] != nil || dict["max_tokens"] != nil))
    }

    private static func stringValue(_ raw: Any?) -> String? {
        if let s = raw as? String { return s }
        if let n = raw as? NSNumber { return n.stringValue }
        return nil
    }

    private static func intValue(_ raw: Any?) -> Int? {
        if let i = raw as? Int { return i }
        if let n = raw as? NSNumber { return n.intValue }
        if let s = raw as? String { return Int(s) }
        return nil
    }

    private static func doubleValue(_ raw: Any?) -> Double? {
        if let d = raw as? Double { return d }
        if let n = raw as? NSNumber { return n.doubleValue }
        if let s = raw as? String { return Double(s) }
        return nil
    }

    private static func boolValue(_ raw: Any?) -> Bool? {
        if let b = raw as? Bool { return b }
        if let n = raw as? NSNumber { return n.boolValue }
        if let s = raw as? String {
            switch s.lowercased() {
            case "true", "1", "yes": return true
            case "false", "0", "no": return false
            default: return nil
            }
        }
        return nil
    }

    private static func stringArray(_ raw: Any?) -> [String] {
        if let arr = raw as? [String] {
            return arr.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        }
        if let str = raw as? String {
            return str.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        }
        return []
    }

    private static func firstNonEmpty(_ values: String?...) -> String? {
        for v in values {
            if let s = v, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return s
            }
        }
        return nil
    }
}
