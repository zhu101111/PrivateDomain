import Foundation

struct AssembledPromptMessage: Identifiable, Sendable {
    let id: UUID
    var role: MessageRole
    var content: String
    var imageFileNames: [String]

    init(id: UUID = UUID(), role: MessageRole, content: String, imageFileNames: [String] = []) {
        self.id = id
        self.role = role
        self.content = content
        self.imageFileNames = imageFileNames
    }
}

struct AssembledPromptResult: Sendable {
    var messages: [AssembledPromptMessage]
    var estimatedPromptTokens: Int
    var effectiveContextLimit: Int
    var includedHistoryCount: Int
    var totalHistoryCount: Int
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

        // Collect all system prompt sections into ONE consolidated leading system prompt
        // so DeepSeek, Claude, Gemini, and OpenAI-compatible reverse proxies NEVER drop history due to multiple/trailing system messages.
        var systemSections: [String] = []
        var nonSystemPrefix: [AssembledPromptMessage] = []
        var trailingSystemGuidance: [String] = []
        var trailingNonSystem: [AssembledPromptMessage] = []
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

            if role == .system {
                if passedChatHistory {
                    trailingSystemGuidance.append(trimmed)
                } else {
                    systemSections.append(trimmed)
                }
            } else {
                let msg = AssembledPromptMessage(role: role, content: trimmed)
                if passedChatHistory {
                    trailingNonSystem.append(msg)
                } else {
                    nonSystemPrefix.append(msg)
                }
            }
        }

        // Depth-positioned lorebook entries & Author's Note & Latest 1-2 Objective Visual Facts
        for entry in matchedLore.atDepth {
            let rendered = MacroEngine.render(entry.content, context: &macroCtx).trimmingCharacters(in: .whitespacesAndNewlines)
            if !rendered.isEmpty {
                trailingSystemGuidance.append(rendered)
            }
        }

        let trimmedAuthorNote = MacroEngine.render(session.authorNote, context: &macroCtx).trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedAuthorNote.isEmpty {
            trailingSystemGuidance.append("[作者注释]\n\(trimmedAuthorNote)")
        }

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
            trailingSystemGuidance.append("[客观画面与空间信息（仅同步时间/布局/位置/菜单等视觉事实，供剧情对齐，勿复述此提示）]\n\(joined)")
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
            trailingSystemGuidance.append(groupNote)
        }

        // Merge trailing system directives cleanly into the single leading system message
        // (eliminating trailing role="system" messages that cause many gateways to discard conversation history)
        if !trailingSystemGuidance.isEmpty {
            systemSections.append("[当前回合特别指令]\n" + trailingSystemGuidance.joined(separator: "\n\n"))
        }

        var prefixMessages: [AssembledPromptMessage] = []
        let consolidatedSystem = systemSections.joined(separator: "\n\n")
        if !consolidatedSystem.isEmpty {
            prefixMessages.append(AssembledPromptMessage(role: .system, content: consolidatedSystem))
        }
        prefixMessages.append(contentsOf: nonSystemPrefix)

        // Effective context window with strong minimum history protection so long presets NEVER wipe chat history
        let effectiveContextLimit = max(8192, session.maxContextTokensOverride ?? preset.maxContextTokens)
        let fixedTokens = (prefixMessages + trailingNonSystem).reduce(0) { $0 + LorebookMatcher.estimateTokens($1.content) + 4 }
        let reserveResponse = max(256, min(preset.maxResponseTokens, effectiveContextLimit / 4))
        let minimumGuaranteedHistory = max(4096, effectiveContextLimit / 3)
        let historyBudget = max(minimumGuaranteedHistory, effectiveContextLimit - fixedTokens - reserveResponse)

        // Trim chat history from newest to oldest within budget, always keeping full recent conversation
        var selectedHistory: [AssembledPromptMessage] = []
        var historyTokens = 0

        for msg in visibleHistory.reversed() {
            var content = msg.content
            if session.stripHTMLFromStoryContext {
                content = AutoContinueMerger.stripHTMLForStoryContext(content)
            }
            let placement: RegexPlacement = (msg.role == .user) ? .userInput : .aiOutput
            content = RegexEngine.apply(regexScripts, to: content, placement: placement, forPrompt: true, macroContext: &macroCtx)

            // Guard against misconfigured regex wiping an entire message to empty when original text was non-empty
            if content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !msg.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                content = AutoContinueMerger.stripHTMLForStoryContext(msg.content)
            }
            if content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && msg.imageFileNames.isEmpty {
                continue
            }

            if session.isGroupChat && msg.role == .assistant && !msg.senderName.isEmpty {
                content = "\(msg.senderName): \(content)"
            }
            let cost = LorebookMatcher.estimateTokens(content) + 4
            if selectedHistory.count >= 4 && historyTokens + cost > historyBudget {
                break
            }
            selectedHistory.append(AssembledPromptMessage(role: msg.role, content: content, imageFileNames: msg.imageFileNames))
            historyTokens += cost
        }
        selectedHistory.reverse()

        var suffixMessages = trailingNonSystem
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
            effectiveContextLimit: effectiveContextLimit,
            includedHistoryCount: selectedHistory.count,
            totalHistoryCount: visibleHistory.count,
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
