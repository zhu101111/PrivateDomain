import Foundation

struct MemoryPlan {
    let pending: [ChatMessage]
    let progress: Int
    let threshold: Int
    let due: Bool
    let anchor: UUID?

    init(_ session: ChatSession) {
        let path = session.activeBranchMessages()
        let sources = Set(session.memoryRecords.compactMap(\.sourceMsgId))
        let index = path.lastIndex { sources.contains($0.id) }
        anchor = index.map { path[$0].id }
        let recent = path.dropFirst((index ?? -1) + 1)
        // One player action, committed scene order or sent cognition starts a turn.
        // Automatic speakers and swipes do not start another one.
        let count = recent.filter {
            $0.cognition?.requestedReply == true ||
            (!$0.isHiddenFromPrompt && ($0.role == .user || $0.senderId == "scene"))
        }.count
        pending = recent.filter(Self.include)
        progress = count
        let interval = session.autoSummaryInterval
        let limit = index == nil ? session.firstSummaryTurn ?? interval : interval
        threshold = max(1, limit)
        due = session.longMemoryEnabled && interval > 0 && count >= max(1, limit) && !pending.isEmpty
    }

    static func include(_ msg: ChatMessage) -> Bool {
        !msg.isHiddenFromPrompt && msg.cognition == nil &&
        (msg.role != .system || msg.senderId == "scene") && !msg.content.isEmpty
    }

    static func batches(_ messages: [ChatMessage], limit: Int = 12000) -> [String] {
        guard limit > 0 else { return [] }
        var result: [String] = []
        var text = ""
        for msg in messages where include(msg) {
            let plain = AutoContinueMerger.stripHTMLForStoryContext(RegexEngine.storyDisplay(msg.content))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !plain.isEmpty else { continue }
            let line = "[\(msg.sceneId)] \(msg.senderName)：\(plain)\n"
            if !text.isEmpty && text.count + line.count > limit {
                result.append(text)
                text = ""
            }
            var rest = line[...]
            while rest.count > limit {
                let cut = rest.index(rest.startIndex, offsetBy: limit)
                result.append(String(rest[..<cut]))
                rest = rest[cut...]
            }
            text += rest
        }
        if !text.isEmpty { result.append(text) }
        return result
    }
}
