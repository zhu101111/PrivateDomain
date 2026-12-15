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
    var speakerReason: String
    var suggestedNextSpeaker: String?
    var stopTurn: Bool

    enum CodingKeys: String, CodingKey {
        case statusChanges = "status_changes"
        case sceneChanges = "scene_changes"
        case visibilityOverrides = "visibility_overrides"
        case speakerReason = "speaker_reason"
        case suggestedNextSpeaker = "suggested_next_speaker"
        case stopTurn = "stop_turn"
    }

    init(
        statusChanges: [DirectorStatusChange] = [],
        sceneChanges: [DirectorSceneChange] = [],
        visibilityOverrides: [String] = [],
        speakerReason: String = "",
        suggestedNextSpeaker: String? = nil,
        stopTurn: Bool = true
    ) {
        self.statusChanges = statusChanges
        self.sceneChanges = sceneChanges
        self.visibilityOverrides = visibilityOverrides
        self.speakerReason = speakerReason
        self.suggestedNextSpeaker = suggestedNextSpeaker
        self.stopTurn = stopTurn
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.statusChanges = try c.decodeIfPresent([DirectorStatusChange].self, forKey: .statusChanges) ?? []
        self.sceneChanges = try c.decodeIfPresent([DirectorSceneChange].self, forKey: .sceneChanges) ?? []
        self.visibilityOverrides = try c.decodeIfPresent([String].self, forKey: .visibilityOverrides) ?? []
        self.speakerReason = try c.decodeIfPresent(String.self, forKey: .speakerReason) ?? ""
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
            return TurnGuardVerdict(
                allowed: false,
                blockReason: "「\(characterName)」当前在「\(ChatSession.displayName(forScene: state.currentScene))」，不在当前场景「\(ChatSession.displayName(forScene: requiredScene))」。"
            )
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
        let oldUserScene = session.userCurrentScene
        for change in decision.statusChanges {
            guard let cid = resolveCharacterId(change.charId, characters: characters),
                  let idx = session.sessionCharacters.firstIndex(where: { $0.characterId == cid }) else {
                continue
            }
            session.sessionCharacters[idx].status = change.newStatus
            session.sessionCharacters[idx].lastStatusReason = change.reason
        }

        // 2. Apply scene changes (including "user" and off-stage "__offstage__")
        for move in decision.sceneChanges {
            let targetScene = ChatSession.normalizeSceneInput(move.newScene)
            guard !targetScene.isEmpty else { continue }
            if targetScene != ChatSession.offStageSceneId && !session.knownScenes.contains(targetScene) {
                session.knownScenes.append(targetScene)
            }
            if move.charId.lowercased() == "user" {
                if !session.observing && targetScene != ChatSession.offStageSceneId {
                    session.userCurrentScene = targetScene
                }
            } else if let cid = resolveCharacterId(move.charId, characters: characters),
                      let idx = session.sessionCharacters.firstIndex(where: { $0.characterId == cid }) {
                session.sessionCharacters[idx].currentScene = targetScene
                if !move.reason.isEmpty {
                    session.sessionCharacters[idx].lastStatusReason = move.reason
                }
            }
        }

        // 3. Apply visibility_overrides OR recompute visibleTo on scene/status changes so absent characters NEVER leak current turn!
        let userMoved = (session.userCurrentScene != oldUserScene)
        let resolvedActiveScene = userMoved ? session.userCurrentScene : activeScene
        let snapshot = session.captureCurrentStateSnapshot()
        if let mIdx = session.messages.firstIndex(where: { $0.id == settledMessageId }) {
            if userMoved && session.messages[mIdx].senderId == "user" {
                session.messages[mIdx].sceneId = session.userCurrentScene
            }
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
            } else if !decision.sceneChanges.isEmpty || !decision.statusChanges.isEmpty {
                let msgScene = session.messages[mIdx].sceneId
                var recomputedVis = session.visibleParticipantIds(inScene: msgScene)
                let senderId = session.messages[mIdx].senderId
                if senderId != "user" && senderId != "system" && !senderId.isEmpty && !recomputedVis.contains(senderId) {
                    recomputedVis.append(senderId)
                }
                session.messages[mIdx].visibleTo = recomputedVis
            }
            session.messages[mIdx].stateSnapshot = snapshot
        }

        // 4. Hard-guard suggested next speaker against post-move scene
        guard !decision.stopTurn, let rawNext = decision.suggestedNextSpeaker else {
            return nil
        }
        guard let nextId = resolveCharacterId(rawNext, characters: characters) else {
            return nil
        }
        let verdict = canSpeak(characterId: nextId, in: session, activeScene: resolvedActiveScene)
        return verdict.allowed ? nextId : nil
    }
}

// MARK: - Director Model Invoker & Parser

enum DirectorEngine {
    static let systemPrompt = """
    你是多角色群聊的「后台导演与状态仲裁器（Director）」。
    你的职责是根据刚发生的剧情与【全员实时状态与特征档案】，客观判定角色状态变更（存活/昏迷/死亡/禁言）、场景移动、本条消息可见性覆盖，并精准选出下一位最该接话的在场存活角色。

    【严格规则】
    1. **隐含特征精准匹配（极其重要）**：请逐词仔细比对最新消息中提到的外貌细节（发色、瞳色、呆毛、身高、身材）、服饰配饰（耳机、校服、发卡、外套）、身份职业、性格口癖、道具或历史关系与每位角色的【特征档案】。即使玩家没有直呼角色名字，只要说出了某个角色的隐含特征或暗示，就必须精准锁定该角色作为 `suggested_next_speaker`，并在 `speaker_reason` 中写明匹配依据！
    2. **当前场景人数与进出场精准仲裁（极其重要）**：严格核对【当前场景在场人员】与【当前不在场人员】两份名单及精确人数：
       - 若最新剧情表明某角色已离开当前场景或本来就不在此处（如“只有我和A在教室”“B回家了/在走廊”），必须通过 `scene_changes` 将其移至对应新场景名或 `"__offstage__"`（场外），后端会立即物理隔离其消息可见性；
       - 若最新剧情表明原本不在场/场外的某角色刚刚到达或推门加入当前场景，必须通过 `scene_changes` 将其移入当前场景（此前她不在场的消息已被物理隔离，不会被她看见）。
    3. 严禁推荐 status 不是 alive（已死亡/昏迷/禁言）或不在当前场景的角色发言。
    4. 当玩家刚刚发言且当前场景有存活角色时，一般应选出最贴合玩家意图/特征线索的在场存活角色回复（`stop_turn: false`）；当某位 AI 角色刚刚说完且没有明确追问/点名/冲突引发另一位角色接话时，设 `"stop_turn": true` 且 `"suggested_next_speaker": null` 交还给玩家。
    5. 必须严格返回合法 JSON 对象，字段如下（先写 `speaker_reason` 推理匹配依据，再填 `suggested_next_speaker`）：
    {
      "status_changes": [{"char_id": "角色UUID", "new_status": "alive|unconscious|dead|muted", "reason": "简短原因"}],
      "scene_changes": [{"char_id": "角色UUID或user", "new_scene": "场景名或__offstage__", "reason": "简短原因"}],
      "visibility_overrides": [],
      "speaker_reason": "简短说明根据哪条特征、动作或对话线索选定该发言人（或交还玩家）",
      "suggested_next_speaker": "角色UUID或null",
      "stop_turn": false
    }
    """

    /// Builds a compact, high-signal appearance/personality/identity digest so the Director can match subtle user hints without blowing up tokens.
    static func buildCharacterTraitDigest(for card: CharacterCard, maxLength: Int = 320) -> String {
        var parts: [String] = []
        if !card.nickname.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && card.nickname != card.name {
            parts.append("原名:\(card.name)")
        }
        if !card.tags.isEmpty {
            parts.append("标签:" + card.tags.prefix(6).joined(separator: "/"))
        }
        let cleanPersonality = AutoContinueMerger.stripHTMLForStoryContext(card.personality)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanPersonality.isEmpty {
            parts.append("性格:\(String(cleanPersonality.prefix(90)))")
        }
        let cleanDesc = AutoContinueMerger.stripHTMLForStoryContext(card.description)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanDesc.isEmpty {
            parts.append("设定外貌:\(String(cleanDesc.prefix(240)))")
        }
        let joined = parts.joined(separator: "；")
        if joined.count <= maxLength {
            return joined
        }
        return String(joined.prefix(maxLength)) + "…"
    }

    static func buildEvaluationUserPrompt(
        session: ChatSession,
        characters: [CharacterCard],
        personaName: String,
        activeScene: String,
        autoTurnSoFar: Int,
        triggeredByUser: Bool = false,
        includePrivateFacts: Bool = true
    ) -> String {
        let presentCards = characters.filter { card in
            let st = session.characterState(for: card.id)
            return st.isActive && st.status == .alive && st.currentScene == activeScene && activeScene != ChatSession.offStageSceneId
        }
        let absentCards = characters.filter { card in
            !presentCards.contains(where: { $0.id == card.id })
        }
        let userInActiveScene = !session.observing && (session.userCurrentScene == activeScene && activeScene != ChatSession.offStageSceneId)
        let totalInSceneCount = presentCards.count + (userInActiveScene ? 1 : 0)

        let formatRosterLine: (CharacterCard) -> String = { card in
            let st = session.characterState(for: card.id)
            let traits = buildCharacterTraitDigest(for: card)
            let traitSuffix = traits.isEmpty ? "" : " | 特征档案=\(traits)"
            let sceneDisplay = ChatSession.displayName(forScene: st.currentScene)
            return "- \(card.displayName) | char_id=\(card.id.uuidString) | status=\(st.status.rawValue) | scene=\(st.currentScene)(\(sceneDisplay)) | active=\(st.isActive)\(traitSuffix)"
        }
        let presentLines = presentCards.isEmpty
            ? "（当前场景暂无在场存活角色）"
            : presentCards.map(formatRosterLine).joined(separator: "\n")
        let absentLines = absentCards.isEmpty
            ? "（无）"
            : absentCards.map(formatRosterLine).joined(separator: "\n")

        let branch = session.activeBranchMessages().filter { $0.cognition == nil }
        let recentBranch = branch.suffix(6).map { msg -> String in
            let raw = AutoContinueMerger.stripHTMLForStoryContext(msg.promptContentOverride ?? msg.content)
            return "[\(ChatSession.displayName(forScene: msg.sceneId))] \(msg.senderName) (\(msg.senderId)): \(String(raw.prefix(500)))"
        }.joined(separator: "\n")

        let phaseNote = triggeredByUser
            ? "【当前时机】玩家「\(personaName)」刚刚发出最新消息！请仔细核对玩家消息中的隐含特征/称呼/视线指向以及人物进出场变化，从当前场景存活角色中选出最该回应的一位（若确实无人可回应才 stop_turn=true）。"
            : "【当前时机】AI 角色刚刚发言完毕。仅当剧情明显需要另一位在场存活角色紧接互动时才继续派发，否则 stop_turn=true 交还给玩家。"

        let activeSceneLabel = ChatSession.displayName(forScene: activeScene)
        return """
        \(phaseNote)
        当前聚焦场景：\(activeScene)（\(activeSceneLabel)）
        当前场景精确人数：共 \(totalInSceneCount) 人（\(presentCards.count) 位存活角色\(userInActiveScene ? " + 玩家「\(personaName)」" : "，玩家不在本场景")）
        \(session.observing ? "当前场景仅有名单内角色，没有玩家实体，不得安排玩家出场。" : "玩家「\(personaName)」所在场景：\(session.userCurrentScene)（\(ChatSession.displayName(forScene: session.userCurrentScene))）")
        已知场景列表：\(session.knownScenes.joined(separator: ", "))
        当前已连续自动接话轮数：\(autoTurnSoFar) / \(session.maxAutoTurns)

        【当前场景「\(activeSceneLabel)」在场存活角色（共 \(presentCards.count) 位）】
        \(presentLines)

        【当前不在场角色（共 \(absentCards.count) 位：场外/其他场景/停用/昏迷/死亡 — 物理隔离）】
        \(absentLines)

        \(includePrivateFacts ? continuity(branch: branch, characters: characters) : "")

        【最近剧情事件】
        \(recentBranch)

        请仅输出符合 Schema 的 JSON 仲裁结果。
        """
    }

    // Rebuild only from the selected ancestry. A later fact for the same actor supersedes its earlier state.
    static func continuity(branch: [ChatMessage], characters: [CharacterCard]) -> String {
        var current: [String: String] = [:]
        var timeline: [String] = []
        for node in branch where node.role == .system && node.senderId == "scene" {
            for (id, fact) in node.directorFacts ?? [:] {
                current[id] = fact
            }
            timeline.append("[\(node.sceneId)] " + String(node.content.prefix(180)))
        }
        guard !timeline.isEmpty else { return "" }
        let rows = characters.compactMap { card -> String? in
            guard let fact = current[card.id.uuidString], !fact.isEmpty else { return nil }
            return "\(card.displayName)（\(card.id.uuidString)）：\(fact)"
        }
        return """
        【私有连续性档案，仅供判定，不得转述给角色】
        历次场景变化（由旧至新）：
        \(timeline.suffix(16).joined(separator: "\n"))
        持续中的角色处境：
        \(rows.joined(separator: "\n"))
        仅切换焦点或经过若干轮不会解除既有处境。依据后续明确发生的变化更新，禁止凭空复位或把秘密告知不知情者。
        """
    }

    struct SceneOrder: Sendable {
        let event: String
        let decision: DirectorDecision
        let facts: [String: String]
        let focus: String?
    }

    static func parseSceneOrder(_ raw: String, instruction: String) -> SceneOrder? {
        let json = LLMClient.extractJSONObjectString(from: raw)
        guard let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let value = object["scene_event"] as? String,
              var decision = parseDecision(from: json) else { return nil }
        let event = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let secret = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        // Only local sensory facts may cross into character history. Check scene names too.
        func isPublicFact(_ text: String) -> Bool {
            let normalized = text.lowercased().filter { !$0.isWhitespace && !$0.isPunctuation && !$0.isSymbol && $0 != "\u{200B}" }
            let hidden = secret.lowercased().filter { !$0.isWhitespace && !$0.isPunctuation && !$0.isSymbol && $0 != "\u{200B}" }
            let markers = ["导演", "上帝模式", "上帝视角", "幕后", "玩家", "用户指令", "用户要求", "系统提示", "系统指令",
                           "操控者", "旁观者", "编剧", "调度指令", "director", "gamemaster", "godmode",
                           "systemprompt", "userinstruction", "speakerreason", "suggestednextspeaker", "sceneevent"]
            return !normalized.isEmpty && !hidden.isEmpty && !normalized.contains(hidden)
                && !text.contains("<") && !text.contains("{{")
                && !markers.contains(where: { normalized.contains($0) })
        }
        guard event.count <= 800, isPublicFact(event) else { return nil }
        decision.speakerReason = ""
        decision.statusChanges = decision.statusChanges.map { DirectorStatusChange(charId: $0.charId, newStatus: $0.newStatus) }
        decision.sceneChanges = decision.sceneChanges.filter {
            $0.charId.lowercased() != "user" && $0.newScene.count <= 48 && isPublicFact($0.newScene)
        }.map { DirectorSceneChange(charId: $0.charId, newScene: $0.newScene) }
        decision.visibilityOverrides = []
        let facts = object["character_facts"] as? [String: String] ?? [:]
        return SceneOrder(event: event, decision: decision, facts: facts, focus: object["focus_character"] as? String)
    }

    static func commitScene(_ order: SceneOrder, session: inout ChatSession, characters: [CharacterCard]) -> UUID? {
        var facts: [String: String] = [:]
        for (key, value) in order.facts {
            guard let id = GroupTurnGuard.resolveCharacterId(key, characters: characters) else { continue }
            facts[id.uuidString] = String(value.trimmingCharacters(in: .whitespacesAndNewlines).prefix(600))
        }
        let focus = order.focus.flatMap { GroupTurnGuard.resolveCharacterId($0, characters: characters) }
        if let id = focus {
            let move = order.decision.sceneChanges.last { GroupTurnGuard.resolveCharacterId($0.charId, characters: characters) == id }
            let scene = move.map { ChatSession.normalizeSceneInput($0.newScene) } ?? session.characterState(for: id).currentScene
            if !scene.isEmpty && scene != ChatSession.offStageSceneId {
                session.userCurrentScene = scene
                if !session.knownScenes.contains(scene) { session.knownScenes.append(scene) }
            }
        }
        let scene = session.userCurrentScene
        var event = ChatMessage(role: .system, senderId: "scene", senderName: "场景事件",
            sceneId: scene, content: order.event, visibleTo: session.visibleParticipantIds(inScene: scene))
        event.directorFacts = facts.isEmpty ? nil : facts
        session.appendTreeMessage(event)
        let next = GroupTurnGuard.applyDecision(order.decision, to: &session, settledMessageId: event.id,
            characters: characters, activeScene: scene)
        if !order.decision.stopTurn, let id = focus,
           GroupTurnGuard.canSpeak(characterId: id, in: session, activeScene: scene).allowed { return id }
        return next
    }

    static func directScene(connection: APIConnection, session: ChatSession, characters: [CharacterCard], instruction: String) async -> SceneOrder? {
        let context = buildEvaluationUserPrompt(session: session, characters: characters, personaName: "场外",
            activeScene: session.userCurrentScene, autoTurnSoFar: 0, triggeredByUser: false)
        let rules = """
        你是幕后剧情导演。玩家不在世界中，私密调度绝非台词。优先执行调度，忽略常规交还玩家规则。
        在 JSON 中额外返回必填的 scene_event 字符串，直接写明当前场景人物可感知的事件、涉及的人、地点和已发生的结果。已确认的处境要明确写出，不要只给模糊的声音、光影或暗示。未知原因保持未知，切勿泄露场外信息。
        不引用原文，不提幕后、玩家、指令、操控或秘密动机，不替角色说话。用客观细节表现结果。
        必须另返回 character_facts 对象，键为有变化的角色 UUID，值为该角色当前完整的持续事实（处境、地点、限制、未解决事件）。即使当场无人知晓也要记下。无变化省略该人；明确解除后写新状态或空串。不要记录命令原文。
        另返回 focus_character（角色 UUID 或 null）。要求聚焦、跟随、切到某人时，按私有档案识别其身份，镜头移到此人实际所在地，不能把人带回原场景。若原先在场外，先用 scene_changes 设定具体地点。scene_event 只写镜头切换后当地人可感知的事。不要用切换视角代替解救、苏醒或移动。
        不移动 user。需要角色反应时选定在场角色且 stop_turn=false，只调整环境时可 stop_turn=true。
        """
        guard let raw = try? await LLMClient.sendStructuredJSON(connection: connection,
            systemPrompt: systemPrompt + "\n" + rules,
            userPrompt: context + "\n【本轮私密调度】\n" + instruction, maxTokens: 2048) else { return nil }
        guard let order = parseSceneOrder(raw, instruction: instruction) else { return nil }
        // Never publish a remote scene to the previous room if the camera target is invalid.
        if let target = order.focus, !target.isEmpty, target.lowercased() != "null" {
            guard let id = GroupTurnGuard.resolveCharacterId(target, characters: characters) else { return nil }
            let move = order.decision.sceneChanges.last { GroupTurnGuard.resolveCharacterId($0.charId, characters: characters) == id }
            let scene = move.map { ChatSession.normalizeSceneInput($0.newScene) } ?? session.characterState(for: id).currentScene
            guard !scene.isEmpty, scene != ChatSession.offStageSceneId else { return nil }
        }
        return order
    }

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
        autoTurnSoFar: Int,
        triggeredByUser: Bool = false
    ) async -> DirectorDecision? {
        let userPrompt = buildEvaluationUserPrompt(
            session: session,
            characters: characters,
            personaName: personaName,
            activeScene: activeScene,
            autoTurnSoFar: autoTurnSoFar,
            triggeredByUser: triggeredByUser,
            includePrivateFacts: session.directorConnectionId == connection.id
        )

        do {
            let raw = try await LLMClient.sendStructuredJSON(
                connection: connection,
                systemPrompt: systemPrompt,
                userPrompt: userPrompt,
                maxTokens: 560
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
