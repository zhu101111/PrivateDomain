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
    // Only explicit writing instructions count. A reference to a book's length is not a request.
    static func requestedTarget(_ prompt: String) -> Int? {
        let pattern = #"(?:输出|生成|创作|写出|写到|写够|写满|写作|写|目标字数|字数要求|字数至少|不少于|至少写|至少输出|至少)\s*(?:\s*(?:正文|故事|小说|剧情|长文|一篇|一个|一段|共计|总计|总共|至少|不少于|约|大约|为|是|达到|[:：]))*\s*([0-9]{1,6}(?:\.[0-9]+)?|[一二两三四五六七八九十])\s*([万千]?)\s*(?:个)?字(?!节|符以内|以内|以下|左右以内)"#
        guard let re = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = prompt as NSString
        for match in re.matches(in: prompt, range: NSRange(location: 0, length: ns.length)).reversed() {
            let before = ns.substring(to: match.range.location).trimmingCharacters(in: .whitespacesAndNewlines)
            if ["不要", "不用", "无需", "不必", "别", "禁止", "不需要", "不"].contains(where: { before.hasSuffix($0) }) { continue }
            let literal = ns.substring(with: match.range(at: 1))
            let unit = ns.substring(with: match.range(at: 2))
            let digits = ["一":1, "二":2, "两":2, "三":3, "四":4, "五":5, "六":6, "七":7, "八":8, "九":9, "十":10]
            let value = Double(literal) ?? Double(digits[literal] ?? 0)
            let count = Int(value * (unit == "万" ? 10000 : unit == "千" ? 1000 : 1))
            if (1...100000).contains(count) { return count }
        }
        return nil
    }

    static func roundLimit(target: Int, override: Int?, presetLimit: Int, usePresetLimit: Bool) -> Int {
        guard target > 0 else { return max(1, min(100, override ?? 1)) }
        let automatic = max(5, (min(target, 100000) + 499) / 500)
        return max(1, min(100, override ?? (usePresetLimit ? presetLimit : automatic)))
    }

    static func progressInstruction(round: Int, written: Int, target: Int) -> String {
        let remaining = max(0, target - written)
        let guide = written == 0 ? "从正文开始。" : "承接末句续写，只输出新增内容，不复述前文。"
        return "【本次创作第\(round)轮】正文目标至少\(target)字，应用实测已写\(written)字，还差\(remaining)字。\(guide)本轮尽量写满\(min(remaining, 3000))字。未达总目标不要提前总结，达到目标后自然收束。不要输出进度说明。"
    }

    static func storyTail(_ text: String, contextLimit: Int) -> String {
        let clean = stripHTMLForStoryContext(RegexEngine.storyDisplay(text))
        return String(clean.suffix(max(1024, min(12000, contextLimit / 3))))
    }

    /// Counts meaningful visible characters (excluding whitespace and HTML tags) for target-length checks.
    static func visibleCharacterCount(_ text: String) -> Int {
        let withoutTags = stripHTMLForStoryContext(RegexEngine.storyDisplay(text)).replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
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

    /// Splits a dedicated HTML renderer model's output into `(skipped, html, visualFacts)`.
    /// Recognizes `<skip/>` when no objective visual scene applies, and extracts `<visual_facts>` (or legacy `<state>`) for zero-bloat story sync.
    static func parseRendererOutput(_ raw: String) -> (skipped: Bool, html: String, visualFacts: String) {
        var working = RegexEngine.extractThinking(from: raw).visibleContent.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = working.lowercased()
        if working.isEmpty
            || lower == "<skip/>"
            || lower == "<skip />"
            || lower == "<skip></skip>"
            || lower == "skip"
            || lower.contains("<skip/>")
            || lower.contains("<skip />") {
            return (true, "", "")
        }

        var facts = ""
        let factPatterns = [
            "<visual_facts>([\\s\\S]*?)</visual_facts>",
            "<state>([\\s\\S]*?)</state>"
        ]
        for pat in factPatterns {
            if let regex = try? NSRegularExpression(pattern: pat, options: [.caseInsensitive]) {
                let ns = working as NSString
                if let match = regex.firstMatch(in: working, options: [], range: NSRange(location: 0, length: ns.length)) {
                    let extracted = ns.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
                    if facts.isEmpty && !extracted.isEmpty {
                        facts = extracted
                    }
                    working = regex.stringByReplacingMatches(in: working, options: [], range: NSRange(location: 0, length: ns.length), withTemplate: "")
                }
            }
        }

        // Unwrap ```html ... ``` wrapper if the renderer model fenced its output
        if let fenceRegex = try? NSRegularExpression(pattern: "```(?:html|htm|svg)?\\s*\\n([\\s\\S]*?)```", options: [.caseInsensitive]) {
            let ns = working as NSString
            if let m = fenceRegex.firstMatch(in: working, options: [], range: NSRange(location: 0, length: ns.length)) {
                working = ns.substring(with: m.range(at: 1))
            }
        }

        let cleanHTML = working.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanHTML.isEmpty else {
            return (true, "", "")
        }

        // Fallback: if a custom prompt forgot <visual_facts>, distill <= 100 chars of stripped plain text so story model still knows the objective visual info
        if facts.isEmpty {
            let plain = stripHTMLForStoryContext(cleanHTML)
                .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !plain.isEmpty {
                facts = String(plain.prefix(100))
            }
        }

        return (false, cleanHTML, String(facts.prefix(160)))
    }

    /// Zero-latency local gate: returns true ONLY when the latest story text OR user request mentions objective visual cues
    /// (time/clock, room layout/spatial position, menu/price list/ticket/map, or explicit HTML test request).
    static func shouldTriggerObjectiveVisualScene(_ text: String, userPromptText: String = "") -> Bool {
        let combined = [userPromptText, text]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        guard !combined.isEmpty else { return false }

        // Check explicit clock format like 23:45 or 08:30
        if combined.range(of: "\\b([01]?\\d|2[0-3]):[0-5]\\d\\b", options: .regularExpression) != nil {
            return true
        }

        let objectiveCues = [
            // Explicit user HTML/card request (status bars are handled by character-card regex/MVU, NOT duplicated here)
            "html", "渲染面板", "可视化卡片", "画一张", "画个表", "画个菜单",
            // Time & clock
            "看时间", "几点", "手表", "怀表", "挂钟", "钟表", "时钟", "表盘", "指针", "闹钟", "倒计时", "时分",
            // Room layout & spatial positions
            "房间布局", "布局", "平面图", "格局", "结构", "方位", "相对位置", "地图", "路线",
            "走廊", "大厅", "入口", "出口", "落地窗", "吧台", "隔间", "楼梯", "楼层", "正中央", "角落", "东南", "西南", "东北", "西北",
            // Menu, lists, tickets & signs
            "菜单", "酒单", "饮品单", "价目", "点菜", "点单", "菜牌", "招牌菜", "甜点", "清单", "车票", "门票", "告示", "公告", "路标", "黑板"
        ]
        return objectiveCues.contains { combined.localizedCaseInsensitiveContains($0) }
    }

    /// Detects whether text contains HTML/CSS/SVG/table/code/rich markdown constructs that benefit from rich WebView rendering.
    static func requiresRichHTMLRendering(_ text: String) -> Bool {
        if text.contains("<") || text.contains("```") {
            let lower = text.lowercased()
            let htmlSignals = [
                "<!doctype", "<html", "<head", "<body", "<script", "<iframe", "<canvas",
                "<div", "<span", "<style", "<table", "<details", "<summary",
                "<svg", "<section", "<article", "<header", "<footer", "<hr",
                "<br", "<img", "<progress", "<meter", "<blockquote", "<h1", "<h2", "<h3",
                "<ul", "<ol", "<li", "<p ", "<p>", "<b", "<i", "<u", "<font",
                "<button", "<form", "<input",
                "```html", "```svg", "```css", "```"
            ]
            for sig in htmlSignals {
                if lower.contains(sig) { return true }
            }
        }
        if text.contains("\n|") && text.contains("|---") { return true }
        if text.hasPrefix("# ") || text.contains("\n# ") || text.contains("\n## ") || text.contains("\n### ") { return true }
        if text.hasPrefix("> ") || text.contains("\n> ") { return true }
        return false
    }
}
