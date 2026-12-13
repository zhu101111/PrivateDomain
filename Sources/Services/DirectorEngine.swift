import Foundation

// MARK: - Director Structured JSON Output Schema

struct DirectorStatusChange: Codable, Equatable, Sendable {
    var charId: String
    var newStatus: CharacterLifeStatus
    var reason: String

    enum CodingKeys: String, CodingKey {
        case charId = "char_id"
        case newStatus = "new_status"
        case reason
    }

    init(charId: String, newStatus: CharacterLifeStatus, reason: String = "") {
        self.charId = charId
        self.newStatus = newStatus
        self.reason = reason
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.charId = try c.decodeIfPresent(String.self, forKey: .charId) ?? ""
        let rawStatus = (try c.decodeIfPresent(String.self, forKey: .newStatus) ?? "alive").lowercased()
        self.newStatus = CharacterLifeStatus(rawValue: rawStatus) ?? .alive
        self.reason = try c.decodeIfPresent(String.self, forKey: .reason) ?? ""
    }
}

struct DirectorSceneChange: Codable, Equatable, Sendable {
    var charId: String
    var newScene: String
    var reason: String

    enum CodingKeys: String, CodingKey {
        case charId = "char_id"
        case newScene = "new_scene"
        case reason
    }

    init(charId: String, newScene: String, reason: String = "") {
        self.charId = charId
        self.newScene = newScene
        self.reason = reason
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.charId = try c.decodeIfPresent(String.self, forKey: .charId) ?? ""
        self.newScene = try c.decodeIfPresent(String.self, forKey: .newScene) ?? "default"
        self.reason = try c.decodeIfPresent(String.self, forKey: .reason) ?? ""
    }
}

struct DirectorDecision: Codable, Equatable, Sendable {
    var statusChanges: [DirectorStatusChange]
    var sceneChanges: [DirectorSceneChange]
    var visibilityOverrides: [String]
    var suggestedNextSpeaker: String?
    var stopTurn: Bool

    enum CodingKeys: String, CodingKey {
        case statusChanges = "status_changes"
        case sceneChanges = "scene_changes"
        case visibilityOverrides = "visibility_overrides"
        case suggestedNextSpeaker = "suggested_next_speaker"
        case stopTurn = "stop_turn"
    }

    init(
        statusChanges: [DirectorStatusChange] = [],
        sceneChanges: [DirectorSceneChange] = [],
        visibilityOverrides: [String] = [],
        suggestedNextSpeaker: String? = nil,
        stopTurn: Bool = true
    ) {
        self.statusChanges = statusChanges
        self.sceneChanges = sceneChanges
        self.visibilityOverrides = visibilityOverrides
        self.suggestedNextSpeaker = suggestedNextSpeaker
        self.stopTurn = stopTurn
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.statusChanges = try c.decodeIfPresent([DirectorStatusChange].self, forKey: .statusChanges) ?? []
        self.sceneChanges = try c.decodeIfPresent([DirectorSceneChange].self, forKey: .sceneChanges) ?? []
        self.visibilityOverrides = try c.decodeIfPresent([String].self, forKey: .visibilityOverrides) ?? []
        self.suggestedNextSpeaker = try c.decodeIfPresent(String.self, forKey: .suggestedNextSpeaker)
        self.stopTurn = try c.decodeIfPresent(Bool.self, forKey: .stopTurn) ?? false
    }
}

// MARK: - Hard Backend Interception Guard & State Applicator

struct TurnGuardVerdict: Equatable, Sendable {
    let allowed: Bool
    let blockReason: String?
}

enum GroupTurnGuard {
    /// Physical backend gate: blocks dead, unconscious, muted, inactive, or off-scene characters from EVER speaking.
    static func canSpeak(
        characterId: UUID,
        in session: ChatSession,
        activeScene: String? = nil,
        characterName: String = "该角色"
    ) -> TurnGuardVerdict {
        let state = session.characterState(for: characterId)
        guard state.isActive else {
            return TurnGuardVerdict(allowed: false, blockReason: "「\(characterName)」已被手动停用，无法发言。")
        }
        switch state.status {
        case .dead:
            return TurnGuardVerdict(allowed: false, blockReason: "「\(characterName)」已死亡（硬拦截禁止发言）。")
        case .unconscious:
            return TurnGuardVerdict(allowed: false, blockReason: "「\(characterName)」处于昏迷状态，无法发言。")
        case .muted:
            return TurnGuardVerdict(allowed: false, blockReason: "「\(characterName)」已被禁言，无法发言。")
        case .alive:
            break
        }
        if let requiredScene = activeScene, state.currentScene != requiredScene {
            return TurnGuardVerdict(allowed: false, blockReason: "「\(characterName)」当前在「\(state.currentScene)」，不在当前场景「\(requiredScene)」。")
        }
        return TurnGuardVerdict(allowed: true, blockReason: nil)
    }

    /// Resolves a raw identifier (UUID string or display name fallback) into a character UUID in this session.
    static func resolveCharacterId(_ raw: String, characters: [CharacterCard]) -> UUID? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.lowercased() != "user", trimmed.lowercased() != "null" else { return nil }
        if let uuid = UUID(uuidString: trimmed), characters.contains(where: { $0.id == uuid }) {
            return uuid
        }
        let cleaned = trimmed.replacingOccurrences(of: "char_", with: "")
        if let uuid = UUID(uuidString: cleaned), characters.contains(where: { $0.id == uuid }) {
            return uuid
        }
        return characters.first(where: {
            $0.name.caseInsensitiveCompare(trimmed) == .orderedSame
                || $0.displayName.caseInsensitiveCompare(trimmed) == .orderedSame
        })?.id
    }

    /// Applies a parsed `DirectorDecision` to the session and records the resulting `stateSnapshot` on the settled message.
    /// Returns the hard-validated next speaker UUID (or nil if blocked / stopped).
    @discardableResult
    static func applyDecision(
        _ decision: DirectorDecision,
        to session: inout ChatSession,
        settledMessageId: UUID,
        characters: [CharacterCard],
        activeScene: String
    ) -> UUID? {
        // 1. Apply status changes (alive / unconscious / dead / muted)
        for change in decision.statusChanges {
            guard let cid = resolveCharacterId(change.charId, characters: characters),
                  let idx = session.sessionCharacters.firstIndex(where: { $0.characterId == cid }) else {
                continue
            }
            session.sessionCharacters[idx].status = change.newStatus
            session.sessionCharacters[idx].lastStatusReason = change.reason
        }

        // 2. Apply scene changes (including "user")
        for move in decision.sceneChanges {
            let targetScene = move.newScene.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !targetScene.isEmpty else { continue }
            if !session.knownScenes.contains(targetScene) {
                session.knownScenes.append(targetScene)
            }
            if move.charId.lowercased() == "user" {
                session.userCurrentScene = targetScene
            } else if let cid = resolveCharacterId(move.charId, characters: characters),
                      let idx = session.sessionCharacters.firstIndex(where: { $0.characterId == cid }) {
                session.sessionCharacters[idx].currentScene = targetScene
                if !move.reason.isEmpty {
                    session.sessionCharacters[idx].lastStatusReason = move.reason
                }
            }
        }

        // 3. Apply visibility_overrides & persist post-settlement state_snapshot onto the message
        let snapshot = session.captureCurrentStateSnapshot()
        if let mIdx = session.messages.firstIndex(where: { $0.id == settledMessageId }) {
            if !decision.visibilityOverrides.isEmpty {
                var resolvedVis: [String] = ["user"]
                for rawId in decision.visibilityOverrides {
                    if rawId.lowercased() == "user" { continue }
                    if let cid = resolveCharacterId(rawId, characters: characters) {
                        if !resolvedVis.contains(cid.uuidString) {
                            resolvedVis.append(cid.uuidString)
                        }
                    }
                }
                session.messages[mIdx].visibleTo = resolvedVis
            }
            session.messages[mIdx].stateSnapshot = snapshot
        }

        // 4. Hard-guard suggested next speaker
        guard !decision.stopTurn, let rawNext = decision.suggestedNextSpeaker else {
            return nil
        }
        guard let nextId = resolveCharacterId(rawNext, characters: characters) else {
            return nil
        }
        let verdict = canSpeak(characterId: nextId, in: session, activeScene: activeScene)
        return verdict.allowed ? nextId : nil
    }
}

// MARK: - Director Model Invoker & Parser

enum DirectorEngine {
    static let systemPrompt = """
    你是多角色群聊的「后台导演与状态仲裁器（Director）」。
    你的职责是根据刚发生的剧情，客观判定角色状态变更（存活/昏迷/死亡/禁言）、场景移动、本条消息可见性覆盖，并决定是否由下一位在场存活角色接话。

    【严格规则】
    1. 严禁推荐 status 不是 alive（已死亡/昏迷/禁言）或不在当前场景的角色发言。
    2. 如果角色只是正常说完一段、适合交还给玩家回应，请设 `"stop_turn": true` 且 `"suggested_next_speaker": null`。
    3. 必须严格返回合法 JSON 对象，字段如下：
    {
      "status_changes": [{"char_id": "角色UUID", "new_status": "alive|unconscious|dead|muted", "reason": "简短原因"}],
      "scene_changes": [{"char_id": "角色UUID或user", "new_scene": "场景名", "reason": "简短原因"}],
      "visibility_overrides": [],
      "suggested_next_speaker": "角色UUID或null",
      "stop_turn": true
    }
    """

    static func parseDecision(from rawJSON: String) -> DirectorDecision? {
        let extracted = LLMClient.extractJSONObjectString(from: rawJSON)
        guard let data = extracted.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(DirectorDecision.self, from: data)
    }

    static func evaluate(
        connection: APIConnection,
        session: ChatSession,
        characters: [CharacterCard],
        personaName: String,
        activeScene: String,
        autoTurnSoFar: Int
    ) async -> DirectorDecision? {
        let rosterLines = characters.map { card -> String in
            let st = session.characterState(for: card.id)
            return "- \(card.displayName) | char_id=\(card.id.uuidString) | status=\(st.status.rawValue) | scene=\(st.currentScene) | active=\(st.isActive)"
        }.joined(separator: "\n")

        let recentBranch = session.activeBranchMessages().suffix(6).map { msg -> String in
            "[\(msg.sceneId)] \(msg.senderName) (\(msg.senderId)): \(String(msg.content.prefix(400)))"
        }.joined(separator: "\n")

        let userPrompt = """
        当前聚焦场景：\(activeScene)
        玩家「\(personaName)」所在场景：\(session.userCurrentScene)
        已知场景列表：\(session.knownScenes.joined(separator: ", "))
        当前已连续自动接话轮数：\(autoTurnSoFar) / \(session.maxAutoTurns)

        【全员实时状态表】
        \(rosterLines)

        【最近剧情事件】
        \(recentBranch)

        请仅输出符合 Schema 的 JSON 仲裁结果。
        """

        do {
            let raw = try await LLMClient.sendStructuredJSON(
                connection: connection,
                systemPrompt: systemPrompt,
                userPrompt: userPrompt,
                maxTokens: 500
            )
            return parseDecision(from: raw)
        } catch {
            return nil
        }
    }

    // MARK: - Pre-Story HTML Intent Analyzer & User Input Sanitizer

    struct HTMLInputAnalysis: Codable, Equatable, Sendable {
        var shouldTriggerHTML: Bool
        var htmlTask: String
        var cleanedStoryInput: String
        var isPureHTMLRequest: Bool

        enum CodingKeys: String, CodingKey {
            case shouldTriggerHTML = "should_trigger_html"
            case htmlTask = "html_task"
            case cleanedStoryInput = "cleaned_story_input"
            case isPureHTMLRequest = "is_pure_html_request"
        }

        init(
            shouldTriggerHTML: Bool = false,
            htmlTask: String = "",
            cleanedStoryInput: String = "",
            isPureHTMLRequest: Bool = false
        ) {
            self.shouldTriggerHTML = shouldTriggerHTML
            self.htmlTask = htmlTask
            self.cleanedStoryInput = cleanedStoryInput
            self.isPureHTMLRequest = isPureHTMLRequest
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.shouldTriggerHTML = try c.decodeIfPresent(Bool.self, forKey: .shouldTriggerHTML) ?? false
            self.htmlTask = try c.decodeIfPresent(String.self, forKey: .htmlTask) ?? ""
            self.cleanedStoryInput = try c.decodeIfPresent(String.self, forKey: .cleanedStoryInput) ?? ""
            self.isPureHTMLRequest = try c.decodeIfPresent(Bool.self, forKey: .isPureHTMLRequest) ?? false
        }
    }

    static let htmlPreFilterSystemPrompt = """
    你是角色扮演应用的「前置导演 · HTML 意图审查与输入净化器」。
    你只关注用户输入中是否包含「HTML / 渲染卡片 / 面板 / 表盘 / 房间缩略图 / 纯文字菜单 / 位置图示」相关的请求或客观视觉线索，负责两件事：
    1. 判定是否需要激发独立 HTML 视觉渲染模型（`should_trigger_html`）并提炼极简任务说明（`html_task`）。
       - 注意：仅在用户显式要求 HTML 渲染测试，或涉及看时间/钟表、房间布局缩略图、方位位置、菜单/酒单/票据等客观视觉元素时设为 true；普通日常对话或亲密大尺度描写一律设 false。
    2. **彻底过滤掉用户输入中所有关于 HTML / 渲染 / 画卡片 / 测试面板的元指令**，只保留纯粹的剧情对话与动作（`cleaned_story_input`），发给剧情生成模型——确保剧情模型完全看不到“HTML”等系统元指令词，避免出戏或抢着输出 HTML。
       - 如果整条输入**完全只是**要求测试/生成 HTML 卡片而没有任何剧情互动，请将 `cleaned_story_input` 设为空字符串 `""` 并将 `is_pure_html_request` 设为 `true`。

    严格输出合法 JSON 对象：
    {
      "should_trigger_html": true,
      "html_task": "给 HTML 模型的具体客观绘制指令（不触发时为空）",
      "cleaned_story_input": "过滤掉 HTML 元指令后的纯剧情用户输入（纯 HTML 请求时为空）",
      "is_pure_html_request": false
    }
    """

    static func parseHTMLInputAnalysis(from rawJSON: String, fallbackOriginalInput: String) -> HTMLInputAnalysis? {
        let extracted = LLMClient.extractJSONObjectString(from: rawJSON)
        guard let data = extracted.data(using: .utf8),
              var decoded = try? JSONDecoder().decode(HTMLInputAnalysis.self, from: data) else {
            return nil
        }
        // Double-ensure no stray raw "html" meta-instruction leaks into cleanedStoryInput
        if decoded.shouldTriggerHTML {
            let trimmedClean = decoded.cleanedStoryInput.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmedClean.isEmpty {
                decoded.isPureHTMLRequest = true
            } else if trimmedClean.localizedCaseInsensitiveContains("html") {
                decoded.cleanedStoryInput = sanitizeHTMLInstructionsLocally(trimmedClean)
                if decoded.cleanedStoryInput.isEmpty {
                    decoded.isPureHTMLRequest = true
                }
            }
        } else if decoded.cleanedStoryInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !decoded.isPureHTMLRequest {
            decoded.cleanedStoryInput = fallbackOriginalInput
        }
        return decoded
    }

    /// Zero-latency local fallback that strips explicit HTML meta-instruction clauses while preserving story prose.
    static func sanitizeHTMLInstructionsLocally(_ input: String) -> String {
        var working = input
        let patterns = [
            "(?:[，,。；;、\\s]*)(?:请|麻烦|顺便|帮我|给我|测试一下|测试用)?[^，,。；;\\n]*?(?:用|使用|输出|生成|渲染|画一个|画个|来个|做个)[^，,。；;\\n]*?html[^，,。；;\\n]*",
            "(?:[，,。；;、\\s]*)[^，,。；;\\n]*?html(?:渲染|卡片|面板|界面|表格|菜单|表盘|测试)?[^，,。；;\\n]*"
        ]
        for pat in patterns {
            working = working.replacingOccurrences(of: pat, with: "", options: [.regularExpression, .caseInsensitive])
        }
        working = working
            .replacingOccurrences(of: "^[，,。；;、\\s]+", with: "", options: .regularExpression)
            .replacingOccurrences(of: "[，,；;、\\s]+$", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return working
    }

    static func evaluateUserInputForHTML(
        connection: APIConnection,
        userInput: String,
        recentContext: String,
        currentScene: String
    ) async -> HTMLInputAnalysis {
        let userPrompt = """
        当前场景：\(currentScene)
        近期上下文（仅供参考）：
        \(recentContext.isEmpty ? "无" : recentContext)

        【玩家最新原始输入】
        \(userInput)

        请仅针对 HTML 视觉需求进行审查与净化过滤，返回严格 JSON。
        """
        do {
            let raw = try await LLMClient.sendStructuredJSON(
                connection: connection,
                systemPrompt: htmlPreFilterSystemPrompt,
                userPrompt: userPrompt,
                maxTokens: 320
            )
            if let parsed = parseHTMLInputAnalysis(from: raw, fallbackOriginalInput: userInput) {
                return parsed
            }
        } catch {
            // Fall through to deterministic local fallback
        }

        let explicitHTMLMention = userInput.localizedCaseInsensitiveContains("html")
            || userInput.contains("渲染面板")
            || userInput.contains("可视化卡片")
        let sanitized = explicitHTMLMention ? sanitizeHTMLInstructionsLocally(userInput) : userInput
        let shouldTrigger = explicitHTMLMention || AutoContinueMerger.shouldTriggerObjectiveVisualScene("", userPromptText: userInput)
        return HTMLInputAnalysis(
            shouldTriggerHTML: shouldTrigger,
            htmlTask: shouldTrigger ? userInput : "",
            cleanedStoryInput: sanitized,
            isPureHTMLRequest: explicitHTMLMention && sanitized.isEmpty
        )
    }
}
