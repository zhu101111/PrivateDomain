import Foundation

enum RegexEngine {
    struct ThinkingExtraction: Sendable {
        let thinking: String
        let privateThought: String
        let visibleContent: String
    }

    /// Applies enabled regex scripts matching the placement and display/prompt scope.
    static func apply(
        _ scripts: [RegexScript],
        to text: String,
        placement: RegexPlacement,
        forPrompt: Bool,
        macroContext: inout MacroContext
    ) -> String {
        var current = text
        for script in scripts where !script.disabled {
            guard script.placement.contains(placement) else { continue }
            if forPrompt && script.markdownOnly && !script.promptOnly { continue }
            if !forPrompt && script.promptOnly && !script.markdownOnly { continue }
            guard !script.findRegex.isEmpty else { continue }

            let renderedPattern = MacroEngine.render(script.findRegex, context: &macroContext)
            let (pattern, options) = parseRegexLiteral(renderedPattern)
            guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { continue }

            let renderedReplace = MacroEngine.render(script.replaceString, context: &macroContext)
            let range = NSRange(location: 0, length: (current as NSString).length)
            var replaced = regex.stringByReplacingMatches(in: current, options: [], range: range, withTemplate: renderedReplace)

            for trim in script.trimStrings where !trim.isEmpty {
                replaced = replaced.replacingOccurrences(of: trim, with: "")
            }
            current = replaced
        }
        return current
    }

    /// Extracts `<think>/<thinking>` (reasoning model CoT) separately from `<thought>/<inner_thought>` (in-character private monologue).
    static func extractThinking(from rawText: String, externalReasoning: String = "") -> ThinkingExtraction {
        var collectedThinking: [String] = []
        var collectedPrivateThoughts: [String] = []
        let trimmedExternal = externalReasoning.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedExternal.isEmpty {
            collectedThinking.append(trimmedExternal)
        }

        var visible = rawText

        // 1. Model CoT reasoning (<think> / <thinking>)
        let closedThinkPattern = "<(?:think|thinking)>([\\s\\S]*?)</(?:think|thinking)>"
        if let regex = try? NSRegularExpression(pattern: closedThinkPattern, options: [.caseInsensitive]) {
            let ns = visible as NSString
            let matches = regex.matches(in: visible, options: [], range: NSRange(location: 0, length: ns.length))
            for m in matches {
                let inner = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
                if !inner.isEmpty { collectedThinking.append(inner) }
            }
            visible = regex.stringByReplacingMatches(in: visible, options: [], range: NSRange(location: 0, length: ns.length), withTemplate: "")
        }
        let openThinkPattern = "<(?:think|thinking)>([\\s\\S]*)$"
        if let openRegex = try? NSRegularExpression(pattern: openThinkPattern, options: [.caseInsensitive]) {
            let ns = visible as NSString
            if let m = openRegex.firstMatch(in: visible, options: [], range: NSRange(location: 0, length: ns.length)) {
                let inner = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
                if !inner.isEmpty { collectedThinking.append(inner) }
                visible = openRegex.stringByReplacingMatches(in: visible, options: [], range: NSRange(location: 0, length: ns.length), withTemplate: "")
            }
        }

        // 2. Character private monologue (<thought> / <inner_thought>) isolated per character in group chat
        let closedThoughtPattern = "<(?:thought|inner_thought)>([\\s\\S]*?)</(?:thought|inner_thought)>"
        if let regex = try? NSRegularExpression(pattern: closedThoughtPattern, options: [.caseInsensitive]) {
            let ns = visible as NSString
            let matches = regex.matches(in: visible, options: [], range: NSRange(location: 0, length: ns.length))
            for m in matches {
                let inner = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
                if !inner.isEmpty { collectedPrivateThoughts.append(inner) }
            }
            visible = regex.stringByReplacingMatches(in: visible, options: [], range: NSRange(location: 0, length: ns.length), withTemplate: "")
        }
        let openThoughtPattern = "<(?:thought|inner_thought)>([\\s\\S]*)$"
        if let openRegex = try? NSRegularExpression(pattern: openThoughtPattern, options: [.caseInsensitive]) {
            let ns = visible as NSString
            if let m = openRegex.firstMatch(in: visible, options: [], range: NSRange(location: 0, length: ns.length)) {
                let inner = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
                if !inner.isEmpty { collectedPrivateThoughts.append(inner) }
                visible = openRegex.stringByReplacingMatches(in: visible, options: [], range: NSRange(location: 0, length: ns.length), withTemplate: "")
            }
        }

        return ThinkingExtraction(
            thinking: collectedThinking.joined(separator: "\n\n"),
            privateThought: collectedPrivateThoughts.joined(separator: "\n\n"),
            visibleContent: visible.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    /// Supports both `/pattern/gim` JS-style regex strings (from SillyTavern/Tavo) and raw ICU regex strings.
    static func parseRegexLiteral(_ raw: String) -> (String, NSRegularExpression.Options) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("/"), let lastSlash = trimmed.lastIndex(of: "/"), lastSlash > trimmed.startIndex else {
            return (trimmed, [.dotMatchesLineSeparators])
        }

        let patternStart = trimmed.index(after: trimmed.startIndex)
        let pattern = String(trimmed[patternStart..<lastSlash])
        let flagsStart = trimmed.index(after: lastSlash)
        let flags = String(trimmed[flagsStart...]).lowercased()

        let validFlags = CharacterSet(charactersIn: "gimsuy")
        guard flags.unicodeScalars.allSatisfy({ validFlags.contains($0) }) else {
            return (trimmed, [.dotMatchesLineSeparators])
        }

        var opts: NSRegularExpression.Options = []
        if flags.contains("i") { opts.insert(.caseInsensitive) }
        if flags.contains("m") { opts.insert(.anchorsMatchLines) }
        if flags.contains("s") { opts.insert(.dotMatchesLineSeparators) }
        return (pattern, opts)
    }
}
