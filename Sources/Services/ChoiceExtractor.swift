import Foundation

/// Parses interactive story choices from explicit `<choices>`/`<options>` tags, HUD option lines (`选项1：...`),
/// or concise trailing numbered/lettered option lists without requiring any card modification.
enum ChoiceExtractor {
    static let promptInstruction = """
    [互动选项协议]
    在本次回复的最末尾，额外输出一个 `<choices>` 块，提供 3～4 个不同倾向的简短行动或对话选项（如稳妥/试探/冒险/日常），每行一条、以数字编号开头，每条控制在 8～22 字以内，不要替 {{user}} 提前执行：
    <choices>
    1. 选项一
    2. 选项二
    3. 选项三
    </choices>
    """

    static let regeneratePrompt = "请保持当前剧情不变，仅针对上一轮结尾重新给出 3～4 个不同风格与走向的新行动选项，用 <choices> 块每行一条编号输出。"

    private static let tagRegex = try? NSRegularExpression(
        pattern: #"<(?:choices|options)>([\s\S]*?)</(?:choices|options)>"#,
        options: [.caseInsensitive]
    )
    private static let hudOptionRegex = try? NSRegularExpression(
        pattern: #"^\s*(?:选项|选择|分支|Option)\s*[1-9A-Za-z一二三四五六]\s*[：:.、\)]\s*(.+?)\s*$"#,
        options: [.caseInsensitive]
    )
    private static let listItemRegex = try? NSRegularExpression(
        pattern: #"^\s*(?:[1-6]\s*[.、\)）]|[A-Fa-f]\s*[.、\)）]|[-*]\s*\[\s*\])\s*(.+?)\s*$"#
    )

    static func stripChoiceTags(from text: String) -> String {
        guard text.contains("<"), let regex = tagRegex else { return text }
        let ns = text as NSString
        let range = NSRange(location: 0, length: ns.length)
        guard regex.firstMatch(in: text, range: range) != nil else { return text }
        return regex.stringByReplacingMatches(in: text, range: range, withTemplate: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func extract(from raw: String) -> [String] {
        guard !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }

        // 1. Explicit <choices> / <options> tag wins.
        if raw.contains("<"), let regex = tagRegex {
            let ns = raw as NSString
            let matches = regex.matches(in: raw, range: NSRange(location: 0, length: ns.length))
            if let last = matches.last {
                let inner = ns.substring(with: last.range(at: 1))
                let parsed = parseLines(inner, allowUnnumbered: true)
                if parsed.count >= 2 { return Array(parsed.prefix(6)) }
            }
        }

        // 2. HUD-style option lines (e.g. `选项1：...` inside `<sherry_hud>` or similar cards).
        if let hudRegex = hudOptionRegex {
            let lines = raw.components(separatedBy: .newlines)
            var found: [String] = []
            for line in lines.reversed() {
                let clean = cleanCandidate(line, with: hudRegex)
                if let clean {
                    found.append(clean)
                    if found.count >= 6 { break }
                } else if !found.isEmpty {
                    let trimmed = line.trimmingCharacters(in: .whitespaces)
                    if !trimmed.isEmpty && !trimmed.hasPrefix("</") && !trimmed.hasPrefix("```") {
                        break
                    }
                }
            }
            found.reverse()
            if found.count >= 2 { return deduplicated(found) }
        }

        // 3. Concise trailing numbered / lettered option block.
        if let listRegex = listItemRegex {
            let lines = raw.components(separatedBy: .newlines)
            var found: [String] = []
            var sawTrailingBlock = false
            for line in lines.reversed() {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.isEmpty || trimmed.hasPrefix("</") || trimmed.hasPrefix("```") {
                    if sawTrailingBlock { continue }
                    continue
                }
                if let clean = cleanCandidate(trimmed, with: listRegex), clean.count >= 2, clean.count <= 48 {
                    sawTrailingBlock = true
                    found.append(clean)
                    if found.count > 6 { return [] }
                } else {
                    break
                }
            }
            found.reverse()
            if (2...6).contains(found.count) {
                return deduplicated(found)
            }
        }
        return []
    }

    private static func parseLines(_ block: String, allowUnnumbered: Bool) -> [String] {
        var result: [String] = []
        for rawLine in block.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            if let hudRegex = hudOptionRegex, let clean = cleanCandidate(trimmed, with: hudRegex) {
                result.append(clean)
            } else if let listRegex = listItemRegex, let clean = cleanCandidate(trimmed, with: listRegex) {
                result.append(clean)
            } else if allowUnnumbered && !trimmed.hasPrefix("<") && trimmed.count <= 60 {
                result.append(trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "-*• ")))
            }
        }
        return deduplicated(result)
    }

    private static func cleanCandidate(_ line: String, with regex: NSRegularExpression) -> String? {
        let ns = line as NSString
        guard let match = regex.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)),
              match.numberOfRanges > 1 else { return nil }
        let value = ns.substring(with: match.range(at: 1))
            .replacingOccurrences(of: #"^["“「『]+|["”」』]+$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    private static func deduplicated(_ items: [String]) -> [String] {
        var seen = Set<String>()
        return items.filter { seen.insert($0).inserted }
    }
}
