import Foundation

/// A fixed slice with overlap keeps distant jumps independent of the distance to the leaf.
struct ChatWindow: Equatable {
    static let size = 30
    private var start: Int?

    func range(count: Int) -> Range<Int> {
        let latest = max(0, count - Self.size)
        let lower = min(latest, max(0, start ?? latest))
        return lower..<min(count, lower + Self.size)
    }

    mutating func focus(_ index: Int) {
        start = max(0, index - Self.size / 2)
    }

    mutating func page(earlier: Bool, count: Int) -> Int? {
        let old = range(count: count)
        guard earlier ? old.lowerBound > 0 : old.upperBound < count else { return nil }
        let stride = Self.size - 5
        start = old.lowerBound + (earlier ? -stride : stride)
        return earlier ? old.lowerBound : old.upperBound - 1
    }
}

enum HistoryScope: String, CaseIterable, Sendable {
    case all = "全部"
    case characters = "角色"
    case player = "我"
    case saved = "收藏"
}

struct HistoryHit: Identifiable, Sendable {
    let id: UUID
    let floor: Int
    let name: String
    let date: Date
    let bookmarked: Bool
    let before: String
    let match: String
    let after: String
}

struct HistorySearch: Equatable, Sendable {
    let query: String
    let scope: HistoryScope
    var limit = 40

    struct Results: Sendable {
        var hits: [HistoryHit] = []
        var count = 0
    }

    // A nonisolated async function runs off the UI actor. Check cancellation for each message.
    func results(in room: ChatSession) async throws -> Results {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var output = Results()
        let path = room.activeBranchIndices()
        for floor in path.indices.reversed() {
            try Task.checkCancellation()
            let message = room.messages[path[floor]]
            guard message.cognition == nil else { continue }
            switch scope {
            case .characters where message.role != .assistant: continue
            case .player where message.role != .user: continue
            case .saved where !message.isBookmarked: continue
            default: break
            }
            let nameMatch = !term.isEmpty && message.senderName.localizedCaseInsensitiveContains(term)
            if term.isEmpty || nameMatch {
                output.count += 1
                if output.hits.count >= limit { continue }
            }
            let raw = message.content
            var text = raw.contains("<") || raw.contains("```")
                ? MediaDraft.visibleText(raw) : raw
            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                text = message.imageFileNames.isEmpty && message.sceneFiles.isEmpty ? "场景卡片或空白消息" : "图片消息"
            }
            let match = term.isEmpty ? nil : text.range(of: term, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive])
            if !term.isEmpty && !nameMatch {
                guard match != nil else { continue }
                output.count += 1
                if output.hits.count >= limit { continue }
            }
            let range = match ?? text.startIndex..<text.startIndex
            let left = text[..<range.lowerBound].suffix(18)
            let right = text[range.upperBound...].prefix(80)
            func clean(_ part: Substring) -> String {
                String(part).replacingOccurrences(of: "\n", with: " ")
            }
            output.hits.append(HistoryHit(
                id: message.id, floor: floor + 1, name: message.senderName, date: message.createdAt,
                bookmarked: message.isBookmarked,
                before: (left.startIndex == text.startIndex ? "" : "…") + clean(left),
                match: clean(text[range].prefix(60)),
                after: clean(right) + (right.endIndex == text.endIndex ? "" : "…")
            ))
        }
        return output
    }
}
