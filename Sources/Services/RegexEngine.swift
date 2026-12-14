import Foundation

enum RegexEngine {
    // Unicode paragraph separator keeps multi-paragraph monologues intact within the existing string schema.
    static let monologueBoundary = "\u{2029}"

    static func monologues(_ raw: String) -> [String] {
        raw.components(separatedBy: monologueBoundary)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    struct ThinkingExtraction: Sendable {
        let thinking: String
        let privateThought: String
        let visibleContent: String
    }

    private final class CompiledRegexCache: @unchecked Sendable {
        static let shared = CompiledRegexCache()
        private let cache: NSCache<NSString, NSRegularExpression> = {
            let c = NSCache<NSString, NSRegularExpression>()
            c.countLimit = 256
            return c
        }()

        func regex(pattern: String, options: NSRegularExpression.Options) -> NSRegularExpression? {
            let key = "\(options.rawValue)#\(pattern)" as NSString
            if let cached = cache.object(forKey: key) {
                return cached
            }
            guard let compiled = try? NSRegularExpression(pattern: pattern, options: options) else {
                return nil
            }
            cache.setObject(compiled, forKey: key)
            return compiled
        }
    }

    /// Applies enabled regex scripts matching the placement, depth bounds, and display/prompt scope.
    /// Uses match-by-match substitution so HTML/CSS/JS replacement templates (containing `$` / `\`) never break,
    /// and supports SillyTavern `{{match}}`, `$0`..`$9`, and `trimStrings`.
    static func apply(
        _ scripts: [RegexScript],
        to text: String,
        placement: RegexPlacement,
        forPrompt: Bool,
        macroContext: inout MacroContext,
        messageDepth: Int? = nil
    ) -> String {
        var current = text
        let hasStatusPanel = !forPrompt && placement == .aiOutput && MVUEngine.hasStatusPlaceholderDisplayRegex(in: scripts)
        for script in scripts where !script.disabled {
            if hasStatusPanel && MVUEngine.isUpdateThoughtTemplate(script) { continue }
            guard script.placement.contains(placement) else { continue }
            if forPrompt && script.markdownOnly && !script.promptOnly { continue }
            if !forPrompt && script.promptOnly && !script.markdownOnly { continue }
            if let depth = messageDepth {
                if let minD = script.minDepth, depth < minD { continue }
                if let maxD = script.maxDepth, depth > maxD { continue }
            }
            guard !script.findRegex.isEmpty else { continue }

            let renderedPattern = MacroEngine.render(script.findRegex, context: &macroContext)
            let (pattern, options) = parseRegexLiteral(renderedPattern)
            guard let regex = CompiledRegexCache.shared.regex(pattern: pattern, options: options) else { continue }

            let renderedReplace = MacroEngine.render(script.replaceString, context: &macroContext)
            current = replaceMatchesSafely(
                regex: regex,
                in: current,
                replacement: renderedReplace,
                trimStrings: script.trimStrings
            )
        }
        return current
    }

    private static func replaceMatchesSafely(
        regex: NSRegularExpression,
        in source: String,
        replacement: String,
        trimStrings: [String]
    ) -> String {
        let ns = source as NSString
        let matches = regex.matches(in: source, options: [], range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return source }

        let mutable = NSMutableString(string: source)
        for match in matches.reversed() {
            var fullMatch = ns.substring(with: match.range)
            for trim in trimStrings where !trim.isEmpty {
                fullMatch = fullMatch.replacingOccurrences(of: trim, with: "")
            }

            var piece = replacement
            // For non-script markdown/plain replacements, convert literal `\n` escapes (from double-escaped JSON regexes) into real newlines
            if !piece.localizedCaseInsensitiveContains("<script") && piece.contains("\\n") {
                piece = piece.replacingOccurrences(of: "\\n", with: "\n")
            }
            // Replace SillyTavern {{match}} token (case-insensitive)
            if piece.localizedCaseInsensitiveContains("{{match}}") {
                piece = piece.replacingOccurrences(of: "\\{\\{match\\}\\}", with: NSRegularExpression.escapedTemplate(for: fullMatch), options: [.regularExpression, .caseInsensitive])
            }

            // Safely substitute $0..$9 capture groups WITHOUT interpreting JS `${var}`, `$(...)`, or backslashes
            piece = substituteCaptureGroups(in: piece, match: match, fullMatch: fullMatch, sourceNS: ns, trimStrings: trimStrings)
            mutable.replaceCharacters(in: match.range, with: piece)
        }
        return mutable as String
    }

    private static func substituteCaptureGroups(
        in template: String,
        match: NSTextCheckingResult,
        fullMatch: String,
        sourceNS: NSString,
        trimStrings: [String]
    ) -> String {
        guard template.contains("$") else { return template }
        let chars = Array(template)
        var out = ""
        out.reserveCapacity(template.count)
        var i = 0
        while i < chars.count {
            if chars[i] == "$" && i + 1 < chars.count {
                let next = chars[i + 1]
                if next == "$" {
                    out.append("$")
                    i += 2
                    continue
                }
                if let digit = next.wholeNumberValue, digit >= 0, digit <= 9 {
                    let nextAfterDigit: Character? = (i + 2 < chars.count) ? chars[i + 2] : nil
                    // Only substitute single-digit $0..$9 when not followed by another digit
                    if nextAfterDigit?.isNumber != true && digit < match.numberOfRanges {
                        if digit == 0 {
                            out.append(fullMatch)
                        } else {
                            let r = match.range(at: digit)
                            if r.location != NSNotFound {
                                var cap = sourceNS.substring(with: r)
                                for trim in trimStrings where !trim.isEmpty {
                                    cap = cap.replacingOccurrences(of: trim, with: "")
                                }
                                out.append(cap)
                            }
                        }
                        i += 2
                        continue
                    }
                }
            }
            out.append(chars[i])
            i += 1
        }
        return out
    }

    /// Extracts `<think>/<thinking>` (reasoning model CoT) separately from `<thought>/<inner_thought>` (in-character private monologue).
    // Display only. Keep original updates intact for MVU, history and card regexes.
    static func storyDisplay(_ raw: String, reasoning: Bool = false) -> String {
        guard raw.contains("<") else { return raw.trimmingCharacters(in: .whitespacesAndNewlines) }
        let tags = reasoning ? "output|update_?variable|update|update_?analysis|json_?patch" : "update_?variable|update|update_?analysis|json_?patch"
        let pattern = #"(<script\b[^>]*>[\s\S]*?</script\s*>|<style\b[^>]*>[\s\S]*?</style\s*>)|<(\#(tags))\b[^>]*>[\s\S]*?(?:</\2\s*>|\z)|</?(?:output|update_?variable|update|update_?analysis|json_?patch|StatusPlaceHolderImpl)\s*/?>|</?(?:out(?:p(?:u(?:t)?)?)?|up[a-z_]*|json[a-z_]*|status[a-z_]*)\z"#
        guard let regex = CompiledRegexCache.shared.regex(pattern: pattern, options: [.caseInsensitive]) else { return raw }
        return regex.stringByReplacingMatches(in: raw, range: NSRange(raw.startIndex..., in: raw), withTemplate: "$1")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func extractThinking(from rawText: String, externalReasoning: String = "") -> ThinkingExtraction {
        var collectedThinking: [String] = []
        var collectedPrivateThoughts: [String] = []
        let trimmedExternal = externalReasoning.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedExternal.isEmpty {
            collectedThinking.append(trimmedExternal)
        }

        guard rawText.contains("<") else {
            return ThinkingExtraction(thinking: trimmedExternal, privateThought: "",
                visibleContent: rawText.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        var visible = rawText

        // 1. Model CoT reasoning (<think> / <thinking>)
        let closedThinkPattern = "<(?:think|thinking)>([\\s\\S]*?)</(?:think|thinking)>"
        if let regex = CompiledRegexCache.shared.regex(pattern: closedThinkPattern, options: [.caseInsensitive]) {
            let ns = visible as NSString
            let matches = regex.matches(in: visible, options: [], range: NSRange(location: 0, length: ns.length))
            for m in matches {
                let inner = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
                if !inner.isEmpty { collectedThinking.append(inner) }
            }
            visible = regex.stringByReplacingMatches(in: visible, options: [], range: NSRange(location: 0, length: ns.length), withTemplate: "")
        }
        let openThinkPattern = "<(?:think|thinking)>([\\s\\S]*)$"
        if let openRegex = CompiledRegexCache.shared.regex(pattern: openThinkPattern, options: [.caseInsensitive]) {
            let ns = visible as NSString
            if let m = openRegex.firstMatch(in: visible, options: [], range: NSRange(location: 0, length: ns.length)) {
                let inner = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
                if !inner.isEmpty { collectedThinking.append(inner) }
                visible = openRegex.stringByReplacingMatches(in: visible, options: [], range: NSRange(location: 0, length: ns.length), withTemplate: "")
            }
        }

        // 2. Character private monologue (<thought> / <inner_thought>) isolated per character in group chat
        let closedThoughtPattern = "<(?:thought|inner_thought)>([\\s\\S]*?)</(?:thought|inner_thought)>"
        if let regex = CompiledRegexCache.shared.regex(pattern: closedThoughtPattern, options: [.caseInsensitive]) {
            let ns = visible as NSString
            let matches = regex.matches(in: visible, options: [], range: NSRange(location: 0, length: ns.length))
            for m in matches {
                let inner = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
                if !inner.isEmpty { collectedPrivateThoughts.append(inner) }
            }
            visible = regex.stringByReplacingMatches(in: visible, options: [], range: NSRange(location: 0, length: ns.length), withTemplate: "")
        }
        let openThoughtPattern = "<(?:thought|inner_thought)>([\\s\\S]*)$"
        if let openRegex = CompiledRegexCache.shared.regex(pattern: openThoughtPattern, options: [.caseInsensitive]) {
            let ns = visible as NSString
            if let m = openRegex.firstMatch(in: visible, options: [], range: NSRange(location: 0, length: ns.length)) {
                let inner = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
                if !inner.isEmpty { collectedPrivateThoughts.append(inner) }
                visible = openRegex.stringByReplacingMatches(in: visible, options: [], range: NSRange(location: 0, length: ns.length), withTemplate: "")
            }
        }

        return ThinkingExtraction(
            thinking: collectedThinking.joined(separator: "\n\n"),
            privateThought: collectedPrivateThoughts.joined(separator: monologueBoundary),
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
