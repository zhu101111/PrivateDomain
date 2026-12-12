import Foundation

struct AssembledPromptMessage: Sendable {
    var role: MessageRole
    var content: String
    var imageFileNames: [String]

    init(role: MessageRole, content: String, imageFileNames: [String] = []) {
        self.role = role
        self.content = content
        self.imageFileNames = imageFileNames
    }
}

struct AssembledPromptResult: Sendable {
    var messages: [AssembledPromptMessage]
    var estimatedPromptTokens: Int
    var triggeredLorebookCount: Int
    var updatedChatVariables: [String: String]
    var updatedGlobalVariables: [String: String]
}

enum PromptAssembler {
    static func assemble(
        session: ChatSession,
        activeCharacter: CharacterCard,
        groupCharacters: [CharacterCard],
        persona: UserPersona,
        preset: ChatPreset,
        lorebooks: [Lorebook],
        regexScripts: [RegexScript],
        globalVariables: [String: String],
        isContinueMode: Bool = false
    ) -> AssembledPromptResult {
        let visibleHistory = session.messages.filter { !$0.isHiddenFromPrompt }
        let lastMsg = visibleHistory.last?.content ?? ""
        let lastUserMsg = visibleHistory.last(where: { $0.role == .user })?.content ?? ""
        let lastCharMsg = visibleHistory.last(where: { $0.role == .assistant })?.content ?? ""

        var macroCtx = MacroContext(
            charName: activeCharacter.displayName,
            userName: persona.name,
            personaDescription: persona.description,
            charDescription: activeCharacter.description,
            charPersonality: activeCharacter.personality,
            scenario: activeCharacter.scenario,
            lastMessage: lastMsg,
            lastUserMessage: lastUserMsg,
            lastCharMessage: lastCharMsg,
            chatVariables: session.chatVariables,
            globalVariables: globalVariables
        )

        // Match lorebooks using recent messages and character scenario
        let recentTexts = visibleHistory.map { $0.content }
        let matchedLore = LorebookMatcher.match(
            lorebooks: lorebooks,
            recentMessages: recentTexts,
            extraScanText: activeCharacter.scenario
        )

        let beforeLoreText = matchedLore.beforeChar
            .map { MacroEngine.render($0.content, context: &macroCtx) }
            .joined(separator: "\n\n")
        let afterLoreText = matchedLore.afterChar
            .map { MacroEngine.render($0.content, context: &macroCtx) }
            .joined(separator: "\n\n")

        // Build non-history blocks before & after chatHistory
        var prefixMessages: [AssembledPromptMessage] = []
        var suffixMessages: [AssembledPromptMessage] = []
        var passedChatHistory = false

        for block in preset.promptBlocks where block.isEnabled {
            if block.kind == .chatHistory {
                passedChatHistory = true
                continue
            }

            let resolvedText = resolveBlockText(
                block: block,
                character: activeCharacter,
                groupCharacters: groupCharacters,
                persona: persona,
                session: session,
                beforeLoreText: beforeLoreText,
                afterLoreText: afterLoreText,
                macroCtx: &macroCtx
            )

            let trimmed = resolvedText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }

            let role: MessageRole = {
                switch block.role {
                case .system: return .system
                case .user: return .user
                case .assistant: return .assistant
                }
            }()

            let msg = AssembledPromptMessage(role: role, content: trimmed)
            if passedChatHistory {
                suffixMessages.append(msg)
            } else {
                prefixMessages.append(msg)
            }
        }

        // Group chat coordination guidance when multiple characters participate
        if session.isGroupChat && groupCharacters.count > 1 {
            let memberSummary = groupCharacters.map { card -> String in
                let desc = card.personality.isEmpty ? String(card.description.prefix(120)) : card.personality
                return "- \(card.displayName)：\(desc)"
            }.joined(separator: "\n")
            let groupNote = """
            [群聊模式] 当前在场角色：
            \(memberSummary)
            现在请仅以「\(activeCharacter.displayName)」的身份发言，不要替其他角色或 \(persona.name) 发言。
            """
            prefixMessages.append(AssembledPromptMessage(role: .system, content: groupNote))
        }

        // Calculate token budget for chat history
        let fixedTokens = (prefixMessages + suffixMessages).reduce(0) { $0 + LorebookMatcher.estimateTokens($1.content) + 4 }
        let reserveResponse = max(256, min(preset.maxResponseTokens, preset.maxContextTokens / 2))
        let historyBudget = max(512, preset.maxContextTokens - fixedTokens - reserveResponse)

        // Trim chat history from newest to oldest within budget
        var selectedHistory: [AssembledPromptMessage] = []
        var historyTokens = 0

        for msg in visibleHistory.reversed() {
            var content = msg.content
            if session.stripHTMLFromStoryContext {
                content = AutoContinueMerger.stripHTMLForStoryContext(content)
            }
            let placement: RegexPlacement = (msg.role == .user) ? .userInput : .aiOutput
            content = RegexEngine.apply(regexScripts, to: content, placement: placement, forPrompt: true, macroContext: &macroCtx)
            if session.isGroupChat && msg.role == .assistant && !msg.senderName.isEmpty {
                content = "\(msg.senderName): \(content)"
            }
            let cost = LorebookMatcher.estimateTokens(content) + 4
            if !selectedHistory.isEmpty && historyTokens + cost > historyBudget {
                break
            }
            selectedHistory.append(AssembledPromptMessage(role: msg.role, content: content, imageFileNames: msg.imageFileNames))
            historyTokens += cost
        }
        selectedHistory.reverse()

        // Inject ONLY the latest 1-2 ultra-compact objective visual facts (zero HTML/CSS markup, stale ones auto-dropped)
        var recentFacts: [String] = []
        for msg in visibleHistory.reversed() {
            let fact = msg.stateDigest.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !fact.isEmpty else { continue }
            if !recentFacts.contains(fact) {
                recentFacts.append(String(fact.prefix(140)))
            }
            if recentFacts.count >= 2 { break }
        }
        if !recentFacts.isEmpty {
            recentFacts.reverse()
            let joined = recentFacts.map { "• \($0)" }.joined(separator: "\n")
            selectedHistory.append(AssembledPromptMessage(
                role: .system,
                content: "[客观画面与空间信息（仅同步时间/布局/位置/菜单等视觉事实，供剧情对齐，勿复述此提示）]\n\(joined)"
            ))
        }

        // Inject depth-positioned lorebook entries and optional Author's Note into history
        for entry in matchedLore.atDepth {
            let rendered = MacroEngine.render(entry.content, context: &macroCtx).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rendered.isEmpty else { continue }
            let insertIndex = max(0, selectedHistory.count - max(0, entry.depth))
            selectedHistory.insert(AssembledPromptMessage(role: .system, content: rendered), at: insertIndex)
        }

        let trimmedAuthorNote = MacroEngine.render(session.authorNote, context: &macroCtx).trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedAuthorNote.isEmpty {
            let insertIndex = max(0, selectedHistory.count - max(0, session.authorNoteDepth))
            selectedHistory.insert(AssembledPromptMessage(role: .system, content: "[作者注释]\n\(trimmedAuthorNote)"), at: insertIndex)
        }

        if isContinueMode {
            suffixMessages.append(AssembledPromptMessage(
                role: .user,
                content: "[系统指令：请紧接着上一条未说完的内容自然续写，不要重复已经写过的句子。]"
            ))
        }

        let finalMessages = prefixMessages + selectedHistory + suffixMessages
        let totalTokens = finalMessages.reduce(0) { $0 + LorebookMatcher.estimateTokens($1.content) + 4 }

        return AssembledPromptResult(
            messages: finalMessages,
            estimatedPromptTokens: totalTokens,
            triggeredLorebookCount: matchedLore.totalCount,
            updatedChatVariables: macroCtx.chatVariables,
            updatedGlobalVariables: macroCtx.globalVariables
        )
    }

    private static func resolveBlockText(
        block: PromptBlock,
        character: CharacterCard,
        groupCharacters: [CharacterCard],
        persona: UserPersona,
        session: ChatSession,
        beforeLoreText: String,
        afterLoreText: String,
        macroCtx: inout MacroContext
    ) -> String {
        switch block.kind {
        case .mainSystem:
            let cardSys = character.systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
            let base = cardSys.isEmpty ? block.content : "\(block.content)\n\n\(cardSys)"
            return MacroEngine.render(base, context: &macroCtx)
        case .worldInfoBefore:
            return beforeLoreText
        case .worldInfoAfter:
            return afterLoreText
        case .persona:
            guard !persona.description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return "" }
            return "[用户身份：\(persona.name)]\n" + MacroEngine.render(persona.description, context: &macroCtx)
        case .charDescription:
            guard !character.description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return "" }
            return "[角色设定：\(character.displayName)]\n" + MacroEngine.render(character.description, context: &macroCtx)
        case .charPersonality:
            guard !character.personality.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return "" }
            return "[角色性格]\n" + MacroEngine.render(character.personality, context: &macroCtx)
        case .scenario:
            guard !character.scenario.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return "" }
            return "[情景与背景]\n" + MacroEngine.render(character.scenario, context: &macroCtx)
        case .dialogueExamples:
            guard !character.messageExample.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return "" }
            return "[对话示例]\n" + MacroEngine.render(character.messageExample, context: &macroCtx)
        case .memorySummary:
            guard session.longMemoryEnabled,
                  !session.memorySummary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return "" }
            return "[长记忆与剧情总结]\n" + MacroEngine.render(session.memorySummary, context: &macroCtx)
        case .postHistoryInstructions:
            let cardPHI = character.postHistoryInstructions.trimmingCharacters(in: .whitespacesAndNewlines)
            let combined = [block.content, cardPHI].filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.joined(separator: "\n")
            return MacroEngine.render(combined, context: &macroCtx)
        case .chatHistory:
            return ""
        case .custom:
            return MacroEngine.render(block.content, context: &macroCtx)
        }
    }
}
