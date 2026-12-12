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
}
