import Foundation

struct AutoContinueProgress: Equatable, Sendable {
    var currentRound: Int
    var maxRounds: Int
    var currentCharacters: Int
    var targetCharacters: Int
    var phaseLabel: String

    init(
        currentRound: Int,
        maxRounds: Int,
        currentCharacters: Int,
        targetCharacters: Int,
        phaseLabel: String = "长文续写"
    ) {
        self.currentRound = currentRound
        self.maxRounds = maxRounds
        self.currentCharacters = currentCharacters
        self.targetCharacters = targetCharacters
        self.phaseLabel = phaseLabel
    }
}

enum AutoContinueMerger {
    /// Counts meaningful visible characters (excluding whitespace and HTML tags) for target-length checks.
    static func visibleCharacterCount(_ text: String) -> Int {
        let withoutTags = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        return withoutTags.unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) }.count
    }

    /// Seamlessly appends a continuation chunk onto an existing reply while trimming overlapping prefix sentences that LLMs often echo.
    static func merge(existing: String, continuation: String) -> String {
        let trimmedCont = continuation.trimmingCharacters(in: .newlines)
        guard !trimmedCont.isEmpty else { return existing }
        guard !existing.isEmpty else { return trimmedCont }

        let existingTail = String(existing.suffix(120))
        let maxOverlap = min(existingTail.count, trimmedCont.count, 80)

        if maxOverlap >= 4 {
            let tailChars = Array(existingTail)
            let contChars = Array(trimmedCont)
            for len in stride(from: maxOverlap, through: 4, by: -1) {
                let suffixSlice = tailChars[(tailChars.count - len)..<tailChars.count]
                let prefixSlice = contChars[0..<len]
                if suffixSlice.elementsEqual(prefixSlice) {
                    let remainder = String(contChars[len...])
                    return existing + remainder
                }
            }
        }

        if existing.hasSuffix("\n") || trimmedCont.hasPrefix("\n") {
            return existing + trimmedCont
        }
        return existing + trimmedCont
    }

    /// Strips `<style>`, `<script>`, fenced ```html blocks, and inline HTML tags so the story model's context is never bloated by UI markup.
    static func stripHTMLForStoryContext(_ text: String) -> String {
        var cleaned = text
        let blockPatterns = [
            "<style[^>]*>[\\s\\S]*?</style>",
            "<script[^>]*>[\\s\\S]*?</script>",
            "<svg[^>]*>[\\s\\S]*?</svg>",
            "```(?:html|htm|css|svg)[\\s\\S]*?```"
        ]
        for pat in blockPatterns {
            cleaned = cleaned.replacingOccurrences(of: pat, with: "", options: [.regularExpression, .caseInsensitive])
        }
        // Strip remaining HTML tags if present while keeping readable text
        cleaned = cleaned.replacingOccurrences(of: "</?(?:div|span|table|thead|tbody|tr|td|th|details|summary|section|article|header|footer|progress|meter|hr|br|img|p|b|i|u|font)[^>]*>", with: "", options: [.regularExpression, .caseInsensitive])
        cleaned = cleaned.replacingOccurrences(of: "\\n{3,}", with: "\n\n", options: .regularExpression)
        return cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Splits a dedicated HTML renderer model's output into `(html, stateDigest)`.
    static func parseRendererOutput(_ raw: String) -> (html: String, stateDigest: String) {
        var working = RegexEngine.extractThinking(from: raw).visibleContent
        var digest = ""

        if let regex = try? NSRegularExpression(pattern: "<state>([\\s\\S]*?)</state>", options: [.caseInsensitive]) {
            let ns = working as NSString
            if let match = regex.firstMatch(in: working, options: [], range: NSRange(location: 0, length: ns.length)) {
                digest = ns.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
                working = regex.stringByReplacingMatches(in: working, options: [], range: NSRange(location: 0, length: ns.length), withTemplate: "")
            }
        }

        // Unwrap ```html ... ``` wrapper if the renderer model fenced its output
        if let fenceRegex = try? NSRegularExpression(pattern: "```(?:html|htm|svg)?\\s*\\n([\\s\\S]*?)```", options: [.caseInsensitive]) {
            let ns = working as NSString
            if let m = fenceRegex.firstMatch(in: working, options: [], range: NSRange(location: 0, length: ns.length)) {
                working = ns.substring(with: m.range(at: 1))
            }
        }

        return (working.trimmingCharacters(in: .whitespacesAndNewlines), digest)
    }

    /// Detects whether text contains HTML/CSS/SVG/table/code/rich markdown constructs that benefit from rich WebView rendering.
    static func requiresRichHTMLRendering(_ text: String) -> Bool {
        let lower = text.lowercased()
        let htmlSignals = [
            "<div", "<span", "<style", "<table", "<details", "<summary",
            "<svg", "<section", "<article", "<header", "<footer", "<hr",
            "<br", "<img", "<progress", "<meter", "<blockquote", "<h1", "<h2", "<h3",
            "<ul", "<ol", "<li", "<p ", "<p>", "<b", "<i", "<u", "<font",
            "```html", "```svg", "```css", "```"
        ]
        for sig in htmlSignals {
            if lower.contains(sig) { return true }
        }
        if text.contains("\n|") && text.contains("|---") { return true }
        if text.hasPrefix("# ") || text.contains("\n# ") || text.contains("\n## ") || text.contains("\n### ") { return true }
        if text.hasPrefix("> ") || text.contains("\n> ") { return true }
        return false
    }
}
