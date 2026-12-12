import Foundation

enum RegexEngine {
    struct ThinkingExtraction: Sendable {
        let thinking: String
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

    /// Extracts `<think>...</think>` or `<thinking>...</thinking>` blocks (including unfinished streaming blocks).
    static func extractThinking(from rawText: String, externalReasoning: String = "") -> ThinkingExtraction {
        var collectedThinking: [String] = []
        let trimmedExternal = externalReasoning.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedExternal.isEmpty {
            collectedThinking.append(trimmedExternal)
        }

        var visible = rawText
        let closedPattern = "<(?:think|thinking|thought)>([\\s\\S]*?)</(?:think|thinking|thought)>"
        if let regex = try? NSRegularExpression(pattern: closedPattern, options: [.caseInsensitive]) {
            let ns = visible as NSString
            let matches = regex.matches(in: visible, options: [], range: NSRange(location: 0, length: ns.length))
            for m in matches {
                let inner = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
                if !inner.isEmpty {
                    collectedThinking.append(inner)
                }
            }
            visible = regex.stringByReplacingMatches(in: visible, options: [], range: NSRange(location: 0, length: ns.length), withTemplate: "")
        }

        // Handle an unclosed streaming <think> block cleanly
        let openPattern = "<(?:think|thinking|thought)>([\\s\\S]*)$"
        if let openRegex = try? NSRegularExpression(pattern: openPattern, options: [.caseInsensitive]) {
            let ns = visible as NSString
            if let m = openRegex.firstMatch(in: visible, options: [], range: NSRange(location: 0, length: ns.length)) {
                let inner = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
                if !inner.isEmpty {
                    collectedThinking.append(inner)
                }
                visible = openRegex.stringByReplacingMatches(in: visible, options: [], range: NSRange(location: 0, length: ns.length), withTemplate: "")
            }
        }

        return ThinkingExtraction(
            thinking: collectedThinking.joined(separator: "\n\n"),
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

        // Ensure trailing suffix only contains valid JS regex flags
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
