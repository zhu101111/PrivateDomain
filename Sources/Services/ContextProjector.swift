import Foundation

/// Unified Context Projector shared by both Single Chat (1-character special case) and Multi-Character Group Chat.
/// Enforces:
/// 1. Tree branch traversal via `parentId` from `activeLeafMessageId`
/// 2. Hard visibility isolation (`targetCharId` must be in `msg.visibleTo`)
/// 3. Role remapping + strict `privateThought` isolation (own thoughts kept, others' thoughts stripped)
/// 4. Prompt-Caching friendly 3-stage layout (Static prefix -> Append-only projected history -> Dynamic live scene/roster/lore suffix)
enum ContextProjector {
    static func project(
        session: ChatSession,
        targetCharacter: CharacterCard,
        groupCharacters: [CharacterCard],
        persona: UserPersona,
        preset: ChatPreset,
        lorebooks: [Lorebook],
        regexScripts: [RegexScript],
        globalVariables: [String: String],
        isContinueMode: Bool = false
    ) -> AssembledPromptResult {
        let targetCharId = targetCharacter.id.uuidString
        let targetState = session.characterState(for: targetCharacter.id)
        let isGroup = session.chatMode == .group || session.isGroupChat || groupCharacters.count > 1

        // 1. Walk parentId chain from active leaf to root
        let branchHistory = session.activeBranchMessages().filter { !$0.isHiddenFromPrompt }

        // 2. Physical hard visibility filter (target character ONLY sees messages where it is in visibleTo)
        let physicallyVisibleHistory: [ChatMessage] = branchHistory.filter { msg in
            if msg.visibleTo.isEmpty { return true } // Backward compat for legacy messages
            return msg.visibleTo.contains(targetCharId)
        }

        let lastMsg = physicallyVisibleHistory.last?.content ?? ""
        let lastUserMsg = physicallyVisibleHistory.last(where: { $0.role == .user })?.content ?? ""
        let lastCharMsg = physicallyVisibleHistory.last(where: { $0.senderId == targetCharId })?.content ?? ""

        var macroCtx = MacroContext(
            charName: targetCharacter.displayName,
            userName: persona.name,
            personaDescription: persona.description,
            charDescription: targetCharacter.description,
            charPersonality: targetCharacter.personality,
            scenario: targetCharacter.scenario,
            lastMessage: lastMsg,
            lastUserMessage: lastUserMsg,
            lastCharMessage: lastCharMsg,
            chatVariables: session.chatVariables,
            globalVariables: globalVariables
        )

        // Match lorebooks using ONLY what this character can physically perceive (prevents cross-room lore leaks!)
        let recentPerceivedTexts = physicallyVisibleHistory.map { $0.content }
        let matchedLore = LorebookMatcher.match(
            lorebooks: lorebooks,
            recentMessages: recentPerceivedTexts,
            extraScanText: targetCharacter.scenario
        )

        // Separate constant lore (cache-stable static prefix) from dynamically triggered lore (dynamic tail)
        let constantLoreText = (matchedLore.beforeChar + matchedLore.afterChar)
            .filter { $0.isConstant }
            .map { MacroEngine.render($0.content, context: &macroCtx) }
            .joined(separator: "\n\n")
        let dynamicLoreText = (matchedLore.beforeChar + matchedLore.afterChar + matchedLore.atDepth)
            .filter { !$0.isConstant }
            .map { MacroEngine.render($0.content, context: &macroCtx) }
            .joined(separator: "\n\n")

        // Stage A: Static Prefix (Prompt-Caching friendly: remains identical across turns)
        var staticSystemSections: [String] = []
        var nonSystemPrefix: [AssembledPromptMessage] = []
        var postHistoryGuidance: [String] = []
        var trailingNonSystem: [AssembledPromptMessage] = []
        var passedChatHistory = false

        for block in preset.promptBlocks where block.isEnabled {
            if block.kind == .chatHistory {
                passedChatHistory = true
                continue
            }

            let resolvedText = resolveStaticOrDynamicBlock(
                block: block,
                character: targetCharacter,
                persona: persona,
                session: session,
                constantLoreText: constantLoreText,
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
                if passedChatHistory || block.kind == .memorySummary || block.kind == .postHistoryInstructions {
                    postHistoryGuidance.append(trimmed)
                } else {
                    staticSystemSections.append(trimmed)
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

        // Role division hint when a dedicated HTML renderer model is attached (prevents story model from outputting raw HTML)
        if session.htmlRendererConnectionId != nil {
            staticSystemSections.append("[职责分工] 本会话已配置独立的视觉渲染模型负责 HTML 界面卡片；你只需专注高质量的纯文学剧情与对话描写，严禁自己输出 HTML/CSS 代码块。")
        }

        // Private monologue formatting convention for multi-character sessions
        if isGroup {
            staticSystemSections.append("[群聊模式 · 内心独白规范] 你正在扮演「\(targetCharacter.displayName)」。如需表达仅自己知道的潜台词或心理活动，请包裹在 `<thought>...</thought>` 标签内（其他角色物理不可见），随后写出对外可见的言行正文。严禁替其他角色或 \(persona.name) 发言。")
        }

        var prefixMessages: [AssembledPromptMessage] = []
        let staticSystemPrompt = staticSystemSections.joined(separator: "\n\n")
        if !staticSystemPrompt.isEmpty {
            prefixMessages.append(AssembledPromptMessage(role: .system, content: staticSystemPrompt))
        }
        prefixMessages.append(contentsOf: nonSystemPrefix)

        // Stage B: Dynamic Context (placed near the tail so static prefix cache stays warm!)
        var dynamicSections: [String] = []

        if isGroup {
            let sceneName = targetState.currentScene
            let presentCharacters = groupCharacters.filter { card in
                let st = session.characterState(for: card.id)
                return st.isActive && st.status == .alive && st.currentScene == sceneName
            }
            var rosterNames = presentCharacters.map(\.displayName)
            if session.userCurrentScene == sceneName {
                rosterNames.insert(persona.name, at: 0)
            }
            let absentNote = groupCharacters.compactMap { card -> String? in
                let st = session.characterState(for: card.id)
                if st.status == .unconscious && st.currentScene == sceneName {
                    return "\(card.displayName)（昏迷）"
                }
                if st.status == .dead && st.currentScene == sceneName {
                    return "\(card.displayName)（已死亡）"
                }
                return nil
            }
            var sceneBrief = "[当前场景状态]\n所在位置：\(sceneName)\n当前在场可互动人员：\(rosterNames.joined(separator: "、"))"
            if !absentNote.isEmpty {
                sceneBrief += "\n同场景失去行动能力：\(absentNote.joined(separator: "、"))"
            }
            sceneBrief += "\n（你只能感知上述在场人员的言行，绝不知道其他房间发生的事或他人的内心想法。）"
            dynamicSections.append(sceneBrief)
        }

        if !dynamicLoreText.isEmpty {
            dynamicSections.append("[当前触发的世界设定]\n\(dynamicLoreText)")
        }

        let trimmedAuthorNote = MacroEngine.render(session.authorNote, context: &macroCtx).trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedAuthorNote.isEmpty {
            dynamicSections.append("[作者注释]\n\(trimmedAuthorNote)")
        }

        // Latest 1-2 ultra-compact objective visual facts from messages visible to this character
        var recentFacts: [String] = []
        for msg in physicallyVisibleHistory.reversed() {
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
            dynamicSections.append("[客观画面与空间信息（仅同步时间/布局/位置/菜单等视觉事实，供剧情对齐，勿复述此提示）]\n\(joined)")
        }

        if !postHistoryGuidance.isEmpty {
            dynamicSections.append(postHistoryGuidance.joined(separator: "\n\n"))
        }

        // Stage C: Project & trim filtered history with strict role remapping + private_thought isolation
        let effectiveContextLimit = max(8192, session.maxContextTokensOverride ?? preset.maxContextTokens)
        let dynamicTailText = dynamicSections.joined(separator: "\n\n")
        let fixedTokens = (prefixMessages + trailingNonSystem).reduce(0) { $0 + LorebookMatcher.estimateTokens($1.content) + 4 }
            + LorebookMatcher.estimateTokens(dynamicTailText)
        let reserveResponse = max(256, min(preset.maxResponseTokens, effectiveContextLimit / 4))
        let minimumGuaranteedHistory = max(4096, effectiveContextLimit / 3)
        let historyBudget = max(minimumGuaranteedHistory, effectiveContextLimit - fixedTokens - reserveResponse)

        var selectedHistory: [AssembledPromptMessage] = []
        var historyTokens = 0

        for msg in physicallyVisibleHistory.reversed() {
            var body = msg.content
            if session.stripHTMLFromStoryContext {
                body = AutoContinueMerger.stripHTMLForStoryContext(body)
            }
            let placement: RegexPlacement = (msg.role == .user) ? .userInput : .aiOutput
            body = RegexEngine.apply(regexScripts, to: body, placement: placement, forPrompt: true, macroContext: &macroCtx)

            if body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !msg.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                body = AutoContinueMerger.stripHTMLForStoryContext(msg.content)
            }
            if body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && msg.imageFileNames.isEmpty {
                continue
            }

            // Role remapping & private_thought isolation
            let isSelf = (msg.senderId == targetCharId) || (!isGroup && msg.role == .assistant)
            let projectedRole: MessageRole
            let projectedContent: String

            if isSelf {
                projectedRole = .assistant
                let ownThought = msg.privateThought.trimmingCharacters(in: .whitespacesAndNewlines)
                if !ownThought.isEmpty {
                    projectedContent = "<thought>\(ownThought)</thought>\n\(body)"
                } else {
                    projectedContent = body
                }
            } else {
                projectedRole = .user
                // Strictly strip private_thought of every other character (physical zero-leak)
                if isGroup {
                    let speakerLabel = msg.senderName.isEmpty ? (msg.role == .user ? persona.name : "他人") : msg.senderName
                    projectedContent = "[\(speakerLabel)]: \(body)"
                } else {
                    projectedContent = body
                }
            }

            let cost = LorebookMatcher.estimateTokens(projectedContent) + 4
            if selectedHistory.count >= 4 && historyTokens + cost > historyBudget {
                break
            }
            selectedHistory.append(AssembledPromptMessage(role: projectedRole, content: projectedContent, imageFileNames: msg.imageFileNames))
            historyTokens += cost
        }
        selectedHistory.reverse()

        // Inject dynamic scene/roster/lore right before the final user turn (or as trailing user guidance)
        // Keeping it out of the leading system prompt maximizes KV Prefix Cache hits on Anthropic/OpenAI/DeepSeek!
        var assembledHistoryAndTail = selectedHistory
        if !dynamicTailText.isEmpty {
            let dynamicBlock = "[\(targetCharacter.displayName) · 实时场景与指令]\n\(dynamicTailText)"
            if let lastIdx = assembledHistoryAndTail.indices.last, assembledHistoryAndTail[lastIdx].role == .user {
                assembledHistoryAndTail[lastIdx].content = "\(dynamicBlock)\n\n\(assembledHistoryAndTail[lastIdx].content)"
            } else {
                assembledHistoryAndTail.append(AssembledPromptMessage(role: .user, content: dynamicBlock))
            }
        }

        var suffixMessages = trailingNonSystem
        if isContinueMode {
            suffixMessages.append(AssembledPromptMessage(
                role: .user,
                content: "[系统指令：请紧接着上一条未说完的内容自然续写，不要重复已经写过的句子。]"
            ))
        }

        let finalMessages = prefixMessages + assembledHistoryAndTail + suffixMessages
        let totalTokens = finalMessages.reduce(0) { $0 + LorebookMatcher.estimateTokens($1.content) + 4 }

        return AssembledPromptResult(
            messages: finalMessages,
            estimatedPromptTokens: totalTokens,
            effectiveContextLimit: effectiveContextLimit,
            includedHistoryCount: selectedHistory.count,
            totalHistoryCount: physicallyVisibleHistory.count,
            triggeredLorebookCount: matchedLore.totalCount,
            updatedChatVariables: macroCtx.chatVariables,
            updatedGlobalVariables: macroCtx.globalVariables
        )
    }

    private static func resolveStaticOrDynamicBlock(
        block: PromptBlock,
        character: CharacterCard,
        persona: UserPersona,
        session: ChatSession,
        constantLoreText: String,
        macroCtx: inout MacroContext
    ) -> String {
        switch block.kind {
        case .mainSystem:
            let cardSys = character.systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
            let base = cardSys.isEmpty ? block.content : "\(block.content)\n\n\(cardSys)"
            return MacroEngine.render(base, context: &macroCtx)
        case .worldInfoBefore:
            return constantLoreText
        case .worldInfoAfter:
            return "" // dynamic lore is injected in Stage B near the tail for prompt-caching friendliness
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
