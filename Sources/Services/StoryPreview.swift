import Foundation
import Combine

enum ChatParagraphs {
    private static let directions = try! NSRegularExpression(pattern: #"(?<!\*)\*(?!\*)[^*\n]+\*(?!\*)|（[^（）\n]*）|\([^()\n]*\)"#)
    private static let speech = try! NSRegularExpression(pattern: #"「([^」]*)」|“([^”]*)”"#)

    static func parts(_ text: String, streaming: Bool = false) -> [String]? {
        guard !text.contains("~~~"), !AutoContinueMerger.requiresRichHTMLRendering(text) else { return nil }
        let lines = text.split(whereSeparator: { $0.isNewline })
        let marked = text.contains("「") || text.contains("」")
        return lines.compactMap { raw in
            let line = String(raw).trimmingCharacters(in: .whitespaces)
            let range = NSRange(line.startIndex..., in: line)
            let quotes = speech.matches(in: line, range: range)
            var value = line
            if !quotes.isEmpty && (marked || line.hasPrefix("“") || line.hasSuffix("”")) {
                value = quotes.compactMap { match in
                    Range(match.range(at: match.range(at: 1).location == NSNotFound ? 2 : 1), in: line)
                        .map { String(line[$0]) }
                }.joined()
            } else if let start = line.firstIndex(of: "「") {
                value = String(line[line.index(after: start)...])
            } else if marked || line.hasPrefix("旁白：") || line.hasPrefix("动作：") {
                return nil
            } else if streaming && (line.hasPrefix("（") || line.hasPrefix("*") || line.hasPrefix("(")) {
                return nil
            }
            value = directions.stringByReplacingMatches(in: value, range: NSRange(value.startIndex..., in: value), withTemplate: "")
                .trimmingCharacters(in: .whitespaces)
            return value.isEmpty ? nil : value
        }
    }
}

struct StoryFrame: Sendable {
    let content: String
    let display: String
    let paragraphs: [String]
    let tail: String
    let reasoning: String
    let thought: String
    let progress: AutoContinueProgress?

    static func extract(_ raw: String, reasoning: String) async -> RegexEngine.ThinkingExtraction {
        RegexEngine.extractThinking(from: raw, externalReasoning: reasoning)
    }

    static func split(_ display: String) -> ([String], String) {
        var rest = display[...]
        var blocks = [String]()
        while let start = rest.index(rest.startIndex, offsetBy: 900, limitedBy: rest.endIndex),
              let newline = rest[start...].firstIndex(of: "\n") {
            blocks.append(String(rest[..<newline]))
            rest = rest[rest.index(after: newline)...]
        }
        return (blocks, String(rest))
    }

    // Nonisolated async work runs on the cooperative executor, away from SwiftUI.
    static func parse(_ raw: String, reasoning: String, prefix: String, priorReasoning: String,
                      priorThought: String, progress: AutoContinueProgress?) async -> StoryFrame {
        let parts = RegexEngine.extractThinking(from: raw, externalReasoning: reasoning)
        let body = prefix.isEmpty ? parts.visibleContent :
            AutoContinueMerger.merge(existing: prefix, continuation: parts.visibleContent)
        var count = progress
        if var value = progress {
            let added = String(decoding: body.utf8.dropFirst(prefix.utf8.count), as: UTF8.self)
            value.currentCharacters += AutoContinueMerger.visibleCharacterCount(added)
            count = value
        }
        let display = RegexEngine.storyDisplay(body)
        let sections = split(display)
        return StoryFrame(content: body, display: display, paragraphs: sections.0, tail: sections.1,
                          reasoning: [priorReasoning, parts.thinking].filter { !$0.isEmpty }.joined(separator: "\n\n"),
                          thought: [priorThought, parts.privateThought].filter { !$0.isEmpty }.joined(separator: RegexEngine.monologueBoundary),
                          progress: count)
    }
}

// Only the active bubble observes this object. The full frame is always available for saving.
final class StoryPreview: ObservableObject {
    static let idle = StoryPreview()
    let objectWillChange = ObservableObjectPublisher()
    private(set) var latest: StoryFrame?
    private(set) var text = ""
    private var playback: Task<Void, Never>?

    @MainActor func present(_ frame: StoryFrame, immediate: Bool = false) {
        let previous = latest
        latest = frame
        guard previous?.display != frame.display || previous?.reasoning != frame.reasoning ||
              previous?.thought != frame.thought || previous?.progress != frame.progress || immediate else { return }
        playback?.cancel()
        objectWillChange.send()
        let target = frame.tail
        // Interpolate only a short append. Never replay an existing chapter or a corrected tag.
        let difference = target.utf8.count - text.utf8.count
        guard !immediate, difference > 1, difference < 512,
              previous?.paragraphs.count == frame.paragraphs.count, target.hasPrefix(text) else { text = target; return }
        let tail = String(target.dropFirst(text.count))
        let characters = Array(tail)
        guard characters.count > 1 else { text = target; return }
        let stride = (characters.count + 2) / 3
        text.append(contentsOf: characters.prefix(stride))
        playback = Task { @MainActor [weak self] in
            var cursor = stride
            while cursor < characters.count {
                do { try await Task.sleep(nanoseconds: 25_000_000) } catch { return }
                guard !Task.isCancelled, let self else { return }
                self.objectWillChange.send()
                let end = min(cursor + stride, characters.count)
                self.text.append(contentsOf: characters[cursor..<end])
                cursor = end
            }
        }
    }

    @MainActor func commit(to message: inout ChatMessage) {
        guard let latest else { return }
        message.content = latest.content
        message.reasoning = latest.reasoning
        message.privateThought = latest.thought
    }

    @MainActor func finish() {
        playback?.cancel()
        playback = nil
        objectWillChange.send()
        latest = nil
        text = ""
    }
}
