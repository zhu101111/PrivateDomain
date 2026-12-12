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

/// Backward-compatible facade that delegates directly to the unified `ContextProjector`
/// so Single Chat and Multi-Character Group Chat share one exact projection & isolation pipeline.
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
        ContextProjector.project(
            session: session,
            targetCharacter: activeCharacter,
            groupCharacters: groupCharacters,
            persona: persona,
            preset: preset,
            lorebooks: lorebooks,
            regexScripts: regexScripts,
            globalVariables: globalVariables,
            isContinueMode: isContinueMode
        )
    }
}
