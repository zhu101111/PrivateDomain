import Foundation
import Combine

struct ChatDraft: Codable, Equatable, Sendable {
    var text = ""
    var director = ""

    var isEmpty: Bool { text.isEmpty && director.isEmpty }
}

/// Only the composer observes typing. The room, HTML cards and message tree stay untouched.
@MainActor
final class ChatDraftBook: ObservableObject {
    @Published private(set) var texts: [UUID: ChatDraft] = [:]
    @Published var images: [UUID: [Data]] = [:]

    func update(_ value: String, in id: UUID, director: Bool) {
        var draft = texts[id] ?? ChatDraft()
        if director { draft.director = value } else { draft.text = value }
        texts[id] = draft.isEmpty ? nil : draft
    }

    func load(from workspace: inout TavernWorkspaceData) {
        images = [:]
        texts = workspace.localDrafts ?? [:]
        workspace.localDrafts = nil
        prune(in: workspace)
    }

    func prune(in workspace: TavernWorkspaceData) {
        let ids = Set(workspace.sessions.map(\.id) + workspace.deletedSessions.map(\.id))
        texts = texts.filter { ids.contains($0.key) }
        images = images.filter { ids.contains($0.key) }
    }

    func hasDraft(_ id: UUID) -> Bool {
        texts[id] != nil || images[id]?.isEmpty == false
    }
}
