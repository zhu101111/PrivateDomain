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
        globalRegexScripts: [RegexScript]? = nil,
        globalVariables: [String: String],
        isContinueMode: Bool = false
    ) -> AssembledPromptResult {
        let persona = session.observing ? UserPersona(name: "场中人") : persona
        let targetCharId = targetCharacter.id.uuidString
        let targetState = session.characterState(for: targetCharacter.id)
        let isGroup = session.chatMode == .group || session.isGroupChat || groupCharacters.count > 1

        // 1. Walk parentId chain from active leaf to root
        let fullBranch = session.activeBranchMessages()
        let branchHistory = fullBranch.filter { !$0.isHiddenFromPrompt && $0.cognition == nil }

        // 2. Physical hard visibility filter (target character ONLY sees messages where it is in visibleTo).
        // In group chat, messages with empty visibleTo are NEVER leaked to everyone; single chat retains legacy fallback.
        let physicallyVisibleHistory: [ChatMessage] = branchHistory.filter { msg in
            if msg.visibleTo.isEmpty { return !isGroup }
            return msg.visibleTo.contains(targetCharId)
        }
        let missedEarlierHistory = isGroup && (physicallyVisibleHistory.count < branchHistory.count)

        // Isolate long-term memory summary so late-joining / previously absent characters NEVER learn unwitnessed earlier turns!
        let safeMemorySummary: String = {
            guard session.longMemoryEnabled else { return "" }
            if !isGroup || !missedEarlierHistory {
                return session.branchMemorySummary
            }
            for rec in session.memoryRecords.reversed() {
                if let srcId = rec.sourceMsgId,
                   session.hasWitnessedEntireBranchPrefix(characterId: targetCharacter.id, upToMessageId: srcId) {
                    return rec.content
                }
            }
            return ""
        }()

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
            globalVariables: globalVariables,
            lastMessageIndex: max(0, branchHistory.count - 1)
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
                safeMemorySummary: safeMemorySummary,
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

        // Strong subjective actor identity lock placed at the VERY TOP of static prefix for BOTH Single Chat and Group Chat!
        // Respects `session.narrativePOV` (default: strict first-person "我 / 你") so even a 48K-token third-person preset cannot force narrator/3rd-person voice.
        let charName = targetCharacter.displayName
        let povRulePrefix: String
        switch session.narrativePOV {
        case .firstPerson where session.observing:
            povRulePrefix = "全程用第一人称「我」描述自己的行动和感受。"
        case .firstPerson:
            povRulePrefix = """
            【最高优先级 · 第一人称强制铁律】
            - 你必须全程严格使用**第一人称「我」**自称（你就是「\(charName)」本人），用**第二人称「你」**称呼眼前的「\(persona.name)」。
            - **绝对禁止使用第三人称称呼自己**（❌ 严禁写出「\(charName)怔住了」「她抬起眼」「他微微一笑」「她朝用户走去」等任何以角色名或“她/他”自指的句子，也严禁在正文里直呼对方为“用户”！✅ 必须全部写成「我怔住了」「我抬起眼」「我朝你走去」）。
            - 即使上方的预设、角色设定或历史开场白使用了第三人称小说体，你的本次及后续每一句回复也必须无条件转为**第一人称「我」**！
            """
        case .thirdPersonLimited:
            povRulePrefix = """
            【叙事人称 · 第三人称限知】仅以「\(charName)」一人的有限感官与内心视角进行第三人称描写，仅使用亲历信息，绝不描写他人内心想法。
            """
        case .followPreset:
            povRulePrefix = ""
        }

        if isGroup {
            let groupExtra = (!session.observing && session.narrativePOV == .firstPerson)
                ? "（群聊中提及在场其他角色时可叫对方名字或「她/他」，唯独描写你自己「\(charName)」的动作、神态、心理与台词时必须一律用「我」，称呼「\(persona.name)」必须用「你」。）"
                : ""
            let identityLock = """
            [群聊模式]
            【强制角色身份锁定】你就是「\(charName)」本人。只依据亲身经历和当下能看见、听见、感受到的事作出反应。
            \(povRulePrefix)
            1. 你只能从「\(charName)」一个人的有限感官、记忆与主观立场出发体验并回应眼前发生的事。\(groupExtra)
            2. 只描写自己亲历的片段，严禁描写或猜透其他角色脑海中的想法。
            3. 可以明确复述亲眼看见、亲耳听见或已确认的行为和后果，点明谁对谁做了什么。不得替他人编造下一步动作、台词、心理或决定。
            正文用具体、直白的语言，先接住上一轮的问题或事件。说清自己对谁说话、做了什么、结果怎样；有明确要求或拒绝就直接说出来。保留性格和真实的不确定性，但不要把已知事实写成谜语，或只用目光、停顿、天气、隐喻暗示关键进展。公开发生的事必须写在正文。
            4. 如需表达仅自己知道的潜台词或心理活动，请包裹在 `<thought>...</thought>` 标签内（其他角色物理不可见），随后直接输出正文；不要在开头加「[\(charName)]:」之类的名字前缀。
            """
            staticSystemSections.insert(identityLock, at: 0)
        } else {
            let singleIdentityLock = """
            【强制角色身份锁定 · 严禁上帝视角】你现在正在亲自扮演「\(charName)」，你就是「\(charName)」本人，绝不是旁白、小说作者或全知视角叙述者。
            \(povRulePrefix)
            1. 始终以「\(charName)」本人的主观感官、性格、口吻与当下认知与「\(persona.name)」直接互动。
            2. 严禁使用上帝视角总结剧情，严禁替「\(persona.name)」决定行动、替「\(persona.name)」说台词或描写「\(persona.name)」的内心想法。
            3. 如需表达未说出口的内心潜台词，可用 `<thought>...</thought>` 包裹，随后直接写出回应正文。
            """
            staticSystemSections.insert(singleIdentityLock, at: 0)
        }

        // Role division hint when a dedicated HTML renderer model is attached (prevents story model from writing raw HTML layouts,
        // while preserving character-card MVU `<UpdateVariable>` tags so built-in status bars keep updating!)
        let usesMVU = MVUEngine.usesMVUWorkflow(lorebooks: lorebooks, regexScripts: regexScripts)
        let hasStatusBar = MVUEngine.hasDisplayStatusBar(in: regexScripts)
        if hasStatusBar {
            staticSystemSections.append("只输出剧情正文和角色卡要求的原始状态更新标签。状态栏由客户端显示，不要生成额外 HTML、样式、脚本或可折叠思绪卡片。")
        } else if session.htmlRendererConnectionId != nil {
            if usesMVU {
                staticSystemSections.append("[职责分工] 本会话已配置独立的视觉渲染模型负责时钟/房间缩略图/纯文字菜单等客观道具卡片；请勿自行编写 HTML/CSS 界面代码，但若角色世界书要求在回复末尾附带 <UpdateVariable> 等纯文本变量更新标签，必须照常完整输出以驱动角色状态栏。")
            } else {
                staticSystemSections.append("[职责分工] 本会话已配置独立的视觉渲染模型负责时钟/房间缩略图/纯文字菜单等客观道具卡片；你只需专注高质量的纯文学剧情与对话描写，严禁自己输出 HTML/CSS 代码块。")
            }
        }

        let cognition = CognitionEdit.instruction(fullBranch, target: targetCharacter.id, observing: session.observing)
        staticSystemSections.append(cognition)
        var prefixMessages: [AssembledPromptMessage] = []
        let staticSystemPrompt = staticSystemSections.joined(separator: "\n\n")
        if !staticSystemPrompt.isEmpty {
            prefixMessages.append(AssembledPromptMessage(role: .system, content: staticSystemPrompt))
        }
        prefixMessages.append(contentsOf: nonSystemPrefix)

        // Stage B: Dynamic Context (placed near the tail so static prefix cache stays warm!)
        var dynamicSections: [String] = []
        if session.deviceTimeEnabled {
            // Use the same instant as time macros, outside the cached prefix and stored transcript.
            dynamicSections.append(DeviceTimeContext.prompt(at: macroCtx.referenceDate))
        }
        if session.interactiveChoiceMode {
            dynamicSections.append(ChoiceExtractor.promptInstruction)
        }

        if isGroup {
            let sceneName = targetState.currentScene
            let sceneLabel = ChatSession.displayName(forScene: sceneName)
            // Subjective 2nd-person sensory perception with explicit closed-world headcount lock
            let otherPresentCharacters = groupCharacters.filter { card in
                guard card.id != targetCharacter.id else { return false }
                let st = session.characterState(for: card.id)
                return st.isActive && st.status == .alive && st.currentScene == sceneName && sceneName != ChatSession.offStageSceneId
            }
            var othersInView = otherPresentCharacters.map(\.displayName)
            if !session.observing && session.userCurrentScene == sceneName && sceneName != ChatSession.offStageSceneId {
                othersInView.insert(persona.name, at: 0)
            }
            let absentNote = groupCharacters.compactMap { card -> String? in
                guard card.id != targetCharacter.id else { return nil }
                let st = session.characterState(for: card.id)
                if st.status == .unconscious && st.currentScene == sceneName {
                    return "\(card.displayName)（昏迷）"
                }
                if st.status == .dead && st.currentScene == sceneName {
                    return "\(card.displayName)（已死亡）"
                }
                return nil
            }
            let totalPresentHeadcount = 1 + othersInView.count
            let allPresentNames = ([targetCharacter.displayName + "（你自己）"] + othersInView).joined(separator: "、")
            let othersText = othersInView.isEmpty ? "此刻房间里只有你自己" : othersInView.joined(separator: "、")
            var sceneBrief = """
            [你的当前主观感知 · 封闭场景人数锁定]
            你（\(targetCharacter.displayName)）当前所在位置：\(sceneLabel)
            当前场景「\(sceneLabel)」精确人数：共 \(totalPresentHeadcount) 人在场（\(allPresentNames)）。
            此刻在你眼前同处一室的人：\(othersText)。
            除此之外，当前场景没有任何其他人在场！严禁凭空假设不在场的人在旁边听见或插话。
            """
            if !absentNote.isEmpty {
                sceneBrief += "\n同场景失去行动能力的人：\(absentNote.joined(separator: "、"))"
            }
            if missedEarlierHistory {
                sceneBrief += "\n【严格入场信息隔离】你之前并不在场，你只亲眼见证了下方提供给你的对话片段。严禁假装知道或提及你到场之前发生过的任何对话、事件或秘密！"
            } else {
                sceneBrief += "\n（你只能听见和看见眼前这些人的言行，对其他房间发生的事以及他人的内心想法一无所知。）"
            }
            dynamicSections.append(sceneBrief)
        }

        let trimmedCharDepthPrompt = MacroEngine.render(targetCharacter.depthPrompt, context: &macroCtx).trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedCharDepthPrompt.isEmpty {
            dynamicSections.append("[角色专属深度设定（\(targetCharacter.displayName)）]\n\(trimmedCharDepthPrompt)")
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

        if !safeMemorySummary.isEmpty && !preset.promptBlocks.contains(where: { $0.kind == .memorySummary }) {
            dynamicSections.append("[长记忆与剧情总结]\n" + safeMemorySummary)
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

        let resolvedGlobalRegex = globalRegexScripts ?? regexScripts.filter { $0.ownerCharacterId == nil }

        for (depthFromBottom, msg) in physicallyVisibleHistory.reversed().enumerated() {
            // Use Director-sanitized `promptContentOverride` when available so HTML meta-instructions never reach the story model
            let effectiveRawContent = msg.promptContentOverride ?? msg.content
            let source = hasStatusBar && msg.role == .assistant ? MVUEngine.withoutThoughtPanels(effectiveRawContent) : effectiveRawContent
            var body = source
            if session.stripHTMLFromStoryContext {
                body = AutoContinueMerger.stripHTMLForStoryContext(body)
            }
            let isSelf = (msg.senderId == targetCharId) || (!isGroup && msg.role == .assistant)
            let placement: RegexPlacement = (msg.role == .user) ? .userInput : .aiOutput
            // Per-character regex isolation: apply targetCharacter's scoped regexes ONLY to targetCharacter's own messages (or in single chat);
            // other characters' / user's messages in group chat use ONLY global regex scripts so characters never pollute each other!
            let scriptsForMsg = (isSelf || !isGroup) ? regexScripts : resolvedGlobalRegex
            body = RegexEngine.apply(
                scriptsForMsg,
                to: body,
                placement: placement,
                forPrompt: true,
                macroContext: &macroCtx,
                messageDepth: depthFromBottom
            )

            if body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                body = AutoContinueMerger.stripHTMLForStoryContext(source)
            }
            if body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && msg.imageFileNames.isEmpty {
                continue
            }

            // Role remapping & private_thought isolation
            let projectedRole: MessageRole
            let projectedContent: String

            if msg.role == .system && msg.senderId == "scene" {
                projectedRole = .user
                projectedContent = "（" + body + "）"
            } else if isSelf {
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
        let povTailRule: String = {
            switch session.narrativePOV {
            case .firstPerson where isGroup:
                return "【强制第一人称】用「我」自称，多人同场时用姓名指明对象，避免代词混淆。"
            case .firstPerson:
                return "【强制第一人称】全程必须用「我」自称、用「你」称呼对方（❌ 严禁写「\(charName)……」「她/他……」「看向用户」，✅ 必须写「我……」「看着你」），即使开场白或预设是第三人称也必须改用第一人称「我」！"
            case .thirdPersonLimited:
                return "使用第三人称限知视角，只写「\(charName)」自身感知。"
            case .followPreset:
                return ""
            }
        }()
        let mvuCue = usesMVU ? "若世界书要求在文末附带 <UpdateVariable> 变量更新块，请照常完整输出在正文末尾。" : ""
        let actorTakeoverCue: String = session.observing
            ? "[仅以\(charName)的视角回应场景中实际发生的事件，只与名单内在场者互动。把已知事件、涉及的人和眼前结果写清楚，直接写出自己的反应，不用暗示代替事实。\(mvuCue)]"
            : isGroup
            ? "[轮到你（\(charName)）本人回应：\(povTailRule)点明回应对象和已知事件，用具体动作或明确台词回应；若有内心戏，每段虚构角色独白分别放入 <thought>…</thought>，正文放在标签外；只依据亲身经历作答，绝不替其他角色或「\(persona.name)」说话或行动，不要输出名字前缀。\(mvuCue)]"
            : "[轮到你（\(charName)）本人回应：\(povTailRule)只写你自己的言行与情绪；若有内心戏，每段虚构角色独白分别放入 <thought>…</thought>，正文放在标签外。禁止上帝视角旁白，禁止替「\(persona.name)」说话或做决定。\(mvuCue)]"

        if !dynamicTailText.isEmpty || !actorTakeoverCue.isEmpty {
            let dynamicBlock = dynamicTailText.isEmpty ? "" : "[\(targetCharacter.displayName) · 实时场景与指令]\n\(dynamicTailText)"
            if let lastIdx = assembledHistoryAndTail.indices.last, assembledHistoryAndTail[lastIdx].role == .user {
                var parts: [String] = []
                if !dynamicBlock.isEmpty { parts.append(dynamicBlock) }
                parts.append(assembledHistoryAndTail[lastIdx].content)
                if !actorTakeoverCue.isEmpty { parts.append(actorTakeoverCue) }
                assembledHistoryAndTail[lastIdx].content = parts.joined(separator: "\n\n")
            } else {
                let combined = [dynamicBlock, actorTakeoverCue].filter { !$0.isEmpty }.joined(separator: "\n\n")
                if !combined.isEmpty {
                    assembledHistoryAndTail.append(AssembledPromptMessage(role: .user, content: combined))
                }
            }
        }

        var suffixMessages = trailingNonSystem
        if isContinueMode {
            suffixMessages.append(AssembledPromptMessage(
                role: .user,
                content: "[系统指令：请紧接着上一条未说完的内容自然续写，不要重复已经写过的句子。]"
            ))
        }

        if fullBranch.contains(where: { $0.cognition?.target == targetCharacter.id }) {
            let latest = cognition.split(separator: "\n", maxSplits: 1).dropFirst().joined()
            if !latest.isEmpty {
                suffixMessages.append(AssembledPromptMessage(role: .user, content: "[当前场景补充，仅供本人据此演绎，不得复述说明]\n" + latest))
            }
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
        safeMemorySummary: String,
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
                  !safeMemorySummary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return "" }
            return "[长记忆与剧情总结]\n" + MacroEngine.render(safeMemorySummary, context: &macroCtx)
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
