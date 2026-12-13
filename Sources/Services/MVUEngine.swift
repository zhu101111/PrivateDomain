import Foundation

/// Zero-dependency SillyTavern / Tavo MVU (Magical Variable Updater) & `<StatusPlaceHolderImpl/>` runtime.
/// - Extracts initial `stat_data` from `[InitVar]` lorebook entries (JSON or indented YAML, even when disabled).
/// - Executes `<UpdateVariable>` / `<update>` blocks (`_.set`, `_.add`, `_.assign`, `_.insert`, `_.remove`, JSON Patch, raw JSON).
/// - Detects active `<StatusPlaceHolderImpl/>` display regexes so AI turns #2+ render status bars reliably.
enum MVUEngine {

    // MARK: - Status Placeholder Detection

    /// Returns true if any enabled display-scope AI-output regex targets `<StatusPlaceHolderImpl/>`.
    static func hasStatusPlaceholderDisplayRegex(in scripts: [RegexScript]) -> Bool {
        scripts.contains { script in
            guard !script.disabled else { return false }
            guard script.placement.contains(.aiOutput) else { return false }
            if script.promptOnly && !script.markdownOnly { return false }
            return script.findRegex.localizedCaseInsensitiveContains("StatusPlaceHolderImpl")
        }
    }

    // This display template wraps the raw MVU payload (including analysis and patches)
    // in a second panel. Keep the independent status placeholder renderer.
    static func isUpdateThoughtTemplate(_ rule: RegexScript) -> Bool {
        guard rule.findRegex.localizedCaseInsensitiveContains("<update") else { return false }
        return rule.replaceString.localizedCaseInsensitiveContains("night-sky-thinking")
            || rule.replaceString.localizedCaseInsensitiveContains("night-sky-complete")
    }

    static func hasDisplayStatusBar(in scripts: [RegexScript]) -> Bool {
        hasStatusPlaceholderDisplayRegex(in: scripts) || scripts.contains { rule in
            guard !rule.disabled, !isUpdateThoughtTemplate(rule), rule.placement.contains(.aiOutput),
                  !rule.promptOnly || rule.markdownOnly else { return false }
            let target = (rule.scriptName + " " + rule.findRegex).lowercased()
            return ["状态栏", "状态条", "statusbar", "status_bar", "status bar", "<status", "<update"].contains { target.contains($0) }
                && rule.replaceString.contains("<")
        }
    }

    /// Returns true if the character's lorebooks or regex scripts use MVU (`<UpdateVariable>` / `<StatusPlaceHolderImpl/>`).
    static func usesMVUWorkflow(lorebooks: [Lorebook], regexScripts: [RegexScript]) -> Bool {
        if hasStatusPlaceholderDisplayRegex(in: regexScripts) {
            return true
        }
        if regexScripts.contains(where: { !$0.disabled && $0.findRegex.localizedCaseInsensitiveContains("UpdateVariable") }) {
            return true
        }
        for book in lorebooks {
            for entry in book.entries {
                if isInitVarEntry(entry) || entry.content.localizedCaseInsensitiveContains("<UpdateVariable") {
                    return true
                }
            }
        }
        return false
    }

    // Inspect model HTML before applying card regexes. Balance nested tags instead of
    // cutting at the first closing div, which would leave the rest of the widget behind.
    static func withoutThoughtPanels(_ raw: String) -> String {
        guard raw.contains("<"), raw.contains("思绪") || raw.contains("思路清晰") else { return raw }
        let ns = raw as NSString
        guard let tags = try? NSRegularExpression(pattern: #"<(/?)(details|div|section|aside|article)\b[^>]*>"#, options: .caseInsensitive) else { return raw }
        var stack: [(name: String, start: Int)] = []
        var removals: [NSRange] = []
        for tag in tags.matches(in: raw, range: NSRange(location: 0, length: ns.length)) {
            let name = ns.substring(with: tag.range(at: 2)).lowercased()
            if tag.range(at: 1).length == 0 {
                stack.append((name, tag.range.location))
                continue
            }
            guard let top = stack.last, top.name == name else { continue }
            stack.removeLast()
            let range = NSRange(location: top.start, length: NSMaxRange(tag.range) - top.start)
            let block = ns.substring(with: range)
            let header = String(block.prefix(2200)).replacingOccurrences(of: #"<[^>]+>|\s+"#, with: "", options: .regularExpression)
            guard header.contains("展开思绪") || header.contains("收起思绪") ||
                  (header.contains("月圆") && header.contains("思路清晰")) else { continue }
            let opening = ns.substring(with: NSRange(location: range.location, length: min(400, range.length))).split(separator: ">").first ?? ""
            guard name == "details" || opening.contains("onclick") || opening.contains("background") ||
                  opening.contains("class=") || opening.contains("style=") else { continue }
            if name != "details", stack.contains(where: { $0.name == "details" }) { continue }
            if let child = removals.last, child.location >= range.location {
                let before = ns.substring(with: NSRange(location: range.location, length: child.location - range.location))
                let after = ns.substring(with: NSRange(location: NSMaxRange(child), length: NSMaxRange(range) - NSMaxRange(child)))
                let surrounding = (before + after).replacingOccurrences(of: #"<[^>]+>|\s+"#, with: "", options: .regularExpression)
                if !surrounding.isEmpty && !surrounding.contains("思路清晰") { continue }
                while let last = removals.last, last.location >= range.location { removals.removeLast() }
            }
            removals.append(range)
        }
        guard !removals.isEmpty else { return raw }
        let result = NSMutableString(string: raw)
        for range in removals.reversed() { result.deleteCharacters(in: range) }
        return (result as String).replacingOccurrences(of: "```(?:html|htm)\\s*```", with: "", options: [.regularExpression, .caseInsensitive])
    }

    static func prepareDisplayInput(for message: ChatMessage, scripts: [RegexScript]) -> String {
        guard message.role == .assistant else { return message.content }
        let input = hasDisplayStatusBar(in: scripts) ? withoutThoughtPanels(message.content) : message.content
        guard hasStatusPlaceholderDisplayRegex(in: scripts),
              !input.localizedCaseInsensitiveContains("<StatusPlaceHolderImpl"),
              !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return input }
        // An unfinished update would otherwise consume the status panel appended below.
        let displayBody = scripts.contains(where: { !$0.disabled && isUpdateThoughtTemplate($0) })
            ? RegexEngine.storyDisplay(input) : input
        return displayBody + "\n<StatusPlaceHolderImpl/>"
    }

    // MARK: - [InitVar] Extraction from Lorebooks

    static func isInitVarEntry(_ entry: LorebookEntry) -> Bool {
        let title = entry.comment.lowercased()
        if title.contains("[initvar]") || title.contains("initvar") || title.contains("变量初始化") || title.contains("初始变量") || title.contains("初始化") || title.contains("变量表") || title.contains("stat_data") {
            return true
        }
        if entry.keys.contains(where: { key in
            let lower = key.lowercased()
            return lower.contains("[initvar]") || lower == "initvar" || lower == "stat_data"
        }) {
            return true
        }
        let trimmed = entry.content.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("stat_data:") || trimmed.hasPrefix("{\"stat_data\"") || trimmed.hasPrefix("```yaml\nstat_data:") {
            return true
        }
        return false
    }

    /// Scans all entries (including disabled ones) across the character's lorebooks for `[InitVar]` JSON/YAML.
    static func extractInitialStatData(from lorebooks: [Lorebook]) -> [String: Any]? {
        var merged: [String: Any] = [:]
        var foundAny = false

        for book in lorebooks {
            for entry in book.entries where isInitVarEntry(entry) {
                let raw = entry.content.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !raw.isEmpty else { continue }
                if let parsed = parseObjectFromLooseJSONOrYAML(raw) {
                    let unwrapped = (parsed["stat_data"] as? [String: Any]) ?? parsed
                    merged = deepMerge(base: merged, overlay: unwrapped)
                    foundAny = true
                }
            }
        }
        return foundAny ? merged : nil
    }

    // MARK: - Serialization & Path Lookup

    static func serializeStatData(_ dict: [String: Any]) -> String? {
        guard JSONSerialization.isValidJSONObject(dict),
              let data = try? JSONSerialization.data(withJSONObject: dict, options: [.sortedKeys]),
              let str = String(data: data, encoding: .utf8) else {
            return nil
        }
        return str
    }

    static func deserializeStatData(_ json: String?) -> [String: Any] {
        guard let json = json?.trimmingCharacters(in: .whitespacesAndNewlines),
              !json.isEmpty,
              let data = json.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return [:]
        }
        return obj
    }

    /// Resolves dotted/bracket paths such as `stat_data`, `stat_data.日期`, `日期[0]`, or `姜来.好感度` to the raw value.
    static func resolveRawValue(_ rawPath: String, in statData: [String: Any]) -> Any? {
        var path = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if path == "stat_data" || path.isEmpty {
            return statData
        }
        if path.hasPrefix("stat_data.") {
            path = String(path.dropFirst("stat_data.".count))
        }
        let tokens = tokenizePath(path)
        guard !tokens.isEmpty else { return statData }
        return getValue(at: tokens, in: statData)
    }

    /// Resolves dotted/bracket paths such as `stat_data.日期`, `日期[0]`, or `姜来.好感度` into a display string.
    static func resolvePath(_ rawPath: String, in statData: [String: Any]) -> String? {
        guard let value = resolveRawValue(rawPath, in: statData) else { return nil }
        return stringifyValue(value)
    }

    /// Recursively strips MVU internal metadata keys starting with `$` (such as `$meta`) per MagVarUpdate spec.
    static func stripDollarKeys(_ value: Any) -> Any {
        if let dict = value as? [String: Any] {
            var cleaned: [String: Any] = [:]
            for (k, v) in dict where !k.hasPrefix("$") {
                cleaned[k] = stripDollarKeys(v)
            }
            return cleaned
        }
        if let arr = value as? [Any] {
            return arr.map { stripDollarKeys($0) }
        }
        return value
    }

    /// Formats a variable value as compact JSON (with `$`-prefixed metadata keys stripped) for `{{get_message_variable::...}}`.
    static func formatAsCompactJSON(_ value: Any) -> String {
        let cleaned = stripDollarKeys(value)
        if let s = cleaned as? String { return s }
        if let b = cleaned as? Bool { return b ? "true" : "false" }
        if let n = cleaned as? NSNumber { return n.stringValue }
        if JSONSerialization.isValidJSONObject(cleaned),
           let data = try? JSONSerialization.data(withJSONObject: cleaned, options: [.sortedKeys]),
           let str = String(data: data, encoding: .utf8) {
            return str
        }
        return "\(cleaned)"
    }

    /// Formats a variable value as clean indented YAML (with `$`-prefixed metadata keys stripped) for `{{format_message_variable::...}}`.
    static func formatAsYAML(_ value: Any, indent: Int = 0) -> String {
        let cleaned = stripDollarKeys(value)
        return renderYAMLNode(cleaned, indent: indent).trimmingCharacters(in: .newlines)
    }

    private static func renderYAMLNode(_ value: Any, indent: Int) -> String {
        let pad = String(repeating: " ", count: indent)
        if let dict = value as? [String: Any] {
            if dict.isEmpty { return "\(pad){}" }
            var lines: [String] = []
            for key in dict.keys.sorted() {
                guard let v = dict[key] else { continue }
                if let childDict = v as? [String: Any], !childDict.isEmpty {
                    lines.append("\(pad)\(key):")
                    lines.append(renderYAMLNode(childDict, indent: indent + 2))
                } else if let childArr = v as? [Any], !childArr.isEmpty {
                    // Render MVU [value, description] 2-element scalar tuples inline for readability
                    if childArr.count == 2, childArr[1] is String, !(childArr[0] is [String: Any]), !(childArr[0] is [Any]) {
                        lines.append("\(pad)\(key): [\(yamlScalar(childArr[0])), \(yamlScalar(childArr[1]))]")
                    } else {
                        lines.append("\(pad)\(key):")
                        lines.append(renderYAMLNode(childArr, indent: indent + 2))
                    }
                } else {
                    lines.append("\(pad)\(key): \(yamlScalar(v))")
                }
            }
            return lines.joined(separator: "\n")
        }
        if let arr = value as? [Any] {
            if arr.isEmpty { return "\(pad)[]" }
            var lines: [String] = []
            for item in arr {
                if let subDict = item as? [String: Any], !subDict.isEmpty {
                    lines.append("\(pad)-")
                    lines.append(renderYAMLNode(subDict, indent: indent + 2))
                } else {
                    lines.append("\(pad)- \(yamlScalar(item))")
                }
            }
            return lines.joined(separator: "\n")
        }
        return "\(pad)\(yamlScalar(value))"
    }

    private static func yamlScalar(_ value: Any) -> String {
        if value is NSNull { return "null" }
        if let b = value as? Bool { return b ? "true" : "false" }
        if let n = value as? NSNumber { return n.stringValue }
        if let d = value as? [String: Any], d.isEmpty { return "{}" }
        if let a = value as? [Any], a.isEmpty { return "[]" }
        let s = "\(value)"
        if s.isEmpty || s.contains(":") || s.contains("#") || s.contains("\n") || s.hasPrefix(" ") || s.hasSuffix(" ") {
            let escaped = s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"").replacingOccurrences(of: "\n", with: "\\n")
            return "\"\(escaped)\""
        }
        return s
    }

    /// Produces a concise diagnostic line for the Right Drawer showing `[InitVar]` hits, `<UpdateVariable>` count, and live `stat_data` keys.
    static func diagnose(
        lorebooks: [Lorebook],
        characterInitialJSON: String = "",
        messages: [ChatMessage],
        currentStatDataJSON: String?
    ) -> String {
        var initEntryCount = 0
        for book in lorebooks {
            initEntryCount += book.entries.filter { isInitVarEntry($0) }.count
        }
        let hasExtInit = !characterInitialJSON.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        var updateBlockCount = 0
        for msg in messages {
            updateBlockCount += extractUpdateBlocks(from: msg.content).count
        }
        let stat = deserializeStatData(currentStatDataJSON)
        let topKeys = stat.keys.filter { !$0.hasPrefix("$") }.sorted()
        let keyPreview = topKeys.isEmpty ? "无" : topKeys.prefix(6).joined(separator: "、") + (topKeys.count > 6 ? "…" : "")
        let extTag = hasExtInit ? "+扩展变量" : ""
        return "InitVar条目: \(initEntryCount)\(extTag) · 更新块: \(updateBlockCount) · stat_data字段(\(topKeys.count)): \(keyPreview)"
    }

    // MARK: - <UpdateVariable> Execution

    /// Parses `<UpdateVariable>...</UpdateVariable>` (and `<update>...</update>`) blocks and applies all updates onto `statData`.
    static func applyUpdateVariables(from text: String, into currentStatData: [String: Any]) -> (updated: [String: Any], changed: Bool) {
        let blocks = extractUpdateBlocks(from: text)
        guard !blocks.isEmpty else { return (currentStatData, false) }

        var working = currentStatData
        var changed = false

        for block in blocks {
            // Strip CoT/analysis wrapper tags before inspecting payload
            let payloadBlock = stripAnalysisTags(block)

            // 1. JSON Patch array support: [{"op": "replace"|"add"|"remove", "path": "/a/b", "value": ...}]
            if let patchOps = parseJSONPatchArray(payloadBlock) {
                if applyJSONPatch(patchOps, to: &working) {
                    changed = true
                }
                continue
            }

            // 2. MVU Lodash-style commands: _.set(...), _.add(...), _.assign(...), _.insert(...), _.remove(...)
            let commands = extractLodashCommands(from: payloadBlock)
            if !commands.isEmpty {
                for cmd in commands {
                    if executeCommand(cmd, on: &working) {
                        changed = true
                    }
                }
                continue
            }

            // 3. Fallback: raw JSON or YAML object inside <UpdateVariable>
            if let obj = parseObjectFromLooseJSONOrYAML(payloadBlock), !obj.isEmpty {
                let unwrapped = (obj["stat_data"] as? [String: Any]) ?? obj
                working = deepMerge(base: working, overlay: unwrapped)
                changed = true
            }
        }

        return (working, changed)
    }

    private static func stripAnalysisTags(_ raw: String) -> String {
        var s = raw
        let patterns = [
            "<(?:analysis|update_analysis|updateanalysis|thought|thinking)>([\\s\\S]*?)</(?:analysis|update_analysis|updateanalysis|thought|thinking)>",
            "</?(?:JSONPatch|json_patch|jsonpatch)[^>]*>"
        ]
        for pat in patterns {
            s = s.replacingOccurrences(of: pat, with: "", options: [.regularExpression, .caseInsensitive])
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func extractUpdateBlocks(from text: String) -> [String] {
        var blocks: [String] = []
        let closedPattern = "<(?:UpdateVariable|update_variable|update|JSONPatch|json_patch)>([\\s\\S]*?)</(?:UpdateVariable|update_variable|update|JSONPatch|json_patch)>"
        if let regex = try? NSRegularExpression(pattern: closedPattern, options: [.caseInsensitive]) {
            let ns = text as NSString
            let matches = regex.matches(in: text, options: [], range: NSRange(location: 0, length: ns.length))
            for m in matches where m.numberOfRanges > 1 {
                let inner = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
                if !inner.isEmpty { blocks.append(inner) }
            }
        }
        // Fallback for an unclosed trailing <UpdateVariable> block (when generation ended before closing tag)
        if blocks.isEmpty {
            let openPattern = "<(?:UpdateVariable|update_variable|update)>([\\s\\S]+)$"
            if let regex = try? NSRegularExpression(pattern: openPattern, options: [.caseInsensitive]) {
                let ns = text as NSString
                if let m = regex.firstMatch(in: text, options: [], range: NSRange(location: 0, length: ns.length)),
                   m.numberOfRanges > 1 {
                    let inner = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !inner.isEmpty { blocks.append(inner) }
                }
            }
        }
        return blocks
    }

    private struct LodashCommand {
        let op: String
        let args: [Any]
    }

    private static func extractLodashCommands(from block: String) -> [LodashCommand] {
        // Strip <Analysis>...</Analysis> or <update_analysis>...</update_analysis> CoT blocks before scanning commands
        var cleaned = block.replacingOccurrences(
            of: "<(?:analysis|update_analysis)>([\\s\\S]*?)</(?:analysis|update_analysis)>",
            with: "",
            options: [.regularExpression, .caseInsensitive]
        )
        cleaned = stripJSComments(cleaned)

        guard let regex = try? NSRegularExpression(pattern: "_\\.(set|add|assign|merge|insert|remove|unset)\\s*\\(", options: [.caseInsensitive]) else {
            return []
        }
        let chars = Array(cleaned)
        let ns = cleaned as NSString
        let matches = regex.matches(in: cleaned, options: [], range: NSRange(location: 0, length: ns.length))
        var result: [LodashCommand] = []

        for match in matches {
            let op = ns.substring(with: match.range(at: 1)).lowercased()
            let openParenUTF16End = match.range.location + match.range.length
            guard let startStrIdx = Range(NSRange(location: openParenUTF16End, length: 0), in: cleaned)?.lowerBound else { continue }
            let startCharIdx = cleaned.distance(from: cleaned.startIndex, to: startStrIdx)
            guard let endCharIdx = findMatchingParen(in: chars, from: startCharIdx) else { continue }
            let argSlice = String(chars[startCharIdx..<endCharIdx])
            let rawArgs = splitTopLevelArguments(argSlice)
            let parsedArgs = rawArgs.map { parseJSValue($0) }
            if !parsedArgs.isEmpty {
                result.append(LodashCommand(op: op, args: parsedArgs))
            }
        }
        return result
    }

    private static func executeCommand(_ cmd: LodashCommand, on root: inout [String: Any]) -> Bool {
        guard let rawPath = cmd.args.first as? String else { return false }
        var path = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if path.hasPrefix("stat_data.") {
            path = String(path.dropFirst("stat_data.".count))
        }
        let tokens = tokenizePath(path)
        guard !tokens.isEmpty else { return false }

        switch cmd.op {
        case "set":
            guard cmd.args.count >= 2 else { return false }
            let existing = getValue(at: tokens, in: root)
            let chosenValue: Any
            if cmd.args.count >= 3 {
                chosenValue = selectMVUSetValue(existing: existing, arg1: cmd.args[1], arg2: cmd.args[2])
            } else {
                chosenValue = cmd.args[1]
            }
            // Preserve MVU [value, description] tuple convention when overwriting a tuple with a scalar
            if var existingArr = existing as? [Any], existingArr.count == 2, existingArr[1] is String, !(chosenValue is [Any]) {
                existingArr[0] = chosenValue
                setValue(existingArr, at: tokens, in: &root)
            } else {
                setValue(chosenValue, at: tokens, in: &root)
            }
            return true

        case "add":
            guard cmd.args.count >= 2, let delta = toDouble(cmd.args[1]) else { return false }
            let existing = getValue(at: tokens, in: root)
            if var existingArr = existing as? [Any], existingArr.count == 2, existingArr[1] is String, let base = toDouble(existingArr[0]) {
                existingArr[0] = normalizedNumber(base + delta)
                setValue(existingArr, at: tokens, in: &root)
            } else {
                let base = toDouble(existing) ?? 0
                setValue(normalizedNumber(base + delta), at: tokens, in: &root)
            }
            return true

        case "assign", "merge":
            if cmd.args.count >= 3, let subKey = cmd.args[1] as? String {
                let combined = tokens + tokenizePath(subKey)
                setValue(cmd.args[2], at: combined, in: &root)
                return true
            } else if cmd.args.count >= 2, let overlay = cmd.args[1] as? [String: Any] {
                let existingDict = (getValue(at: tokens, in: root) as? [String: Any]) ?? [:]
                setValue(deepMerge(base: existingDict, overlay: overlay), at: tokens, in: &root)
                return true
            }
            return false

        case "insert":
            guard cmd.args.count >= 2 else { return false }
            if cmd.args.count >= 3, let subKey = cmd.args[1] as? String {
                let combined = tokens + tokenizePath(subKey)
                setValue(cmd.args[2], at: combined, in: &root)
                return true
            }
            var arr = (getValue(at: tokens, in: root) as? [Any]) ?? []
            arr.append(cmd.args[1])
            setValue(arr, at: tokens, in: &root)
            return true

        case "remove", "unset":
            if cmd.args.count >= 2 {
                if var arr = getValue(at: tokens, in: root) as? [Any] {
                    let targetStr = stringifyValue(cmd.args[1])
                    arr.removeAll { stringifyValue($0) == targetStr }
                    setValue(arr, at: tokens, in: &root)
                    return true
                } else if var dict = getValue(at: tokens, in: root) as? [String: Any], let key = cmd.args[1] as? String {
                    dict.removeValue(forKey: key)
                    setValue(dict, at: tokens, in: &root)
                    return true
                }
            }
            removeValue(at: tokens, in: &root)
            return true

        default:
            return false
        }
    }

    /// Distinguishes MVU 3-arg `_.set(path, oldValue, newValue)` from `_.set(path, newValue, reasonComment)`.
    private static func selectMVUSetValue(existing: Any?, arg1: Any, arg2: Any) -> Any {
        let unwrappedExisting: Any? = {
            if let arr = existing as? [Any], arr.count == 2, arr[1] is String { return arr[0] }
            return existing
        }()
        if let cur = unwrappedExisting, looselyEqual(cur, arg1) {
            return arg2
        }
        if toDouble(arg1) != nil && toDouble(arg2) != nil {
            return arg2
        }
        if let s1 = arg1 as? String {
            let trimmed = s1.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty || trimmed == "—" || trimmed == "-" || trimmed == "无" || trimmed == "未知" || trimmed == "null" {
                return arg2
            }
        }
        if arg1 is NSNull {
            return arg2
        }
        // Standard MVU `_.set('path', old, new)` always puts newValue in arg2 unless arg2 is clearly a long prose comment
        if let s2 = arg2 as? String, s2.count > 40, toDouble(arg1) != nil {
            return arg1
        }
        return arg2
    }

    // MARK: - JSON Patch Support

    private static func parseJSONPatchArray(_ raw: String) -> [[String: Any]]? {
        let cleaned = stripCodeFences(stripJSComments(stripAnalysisTags(raw))).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let firstBracket = cleaned.firstIndex(of: "["),
              let lastBracket = cleaned.lastIndex(of: "]"),
              firstBracket < lastBracket else {
            return nil
        }
        let slice = removeTrailingCommas(String(cleaned[firstBracket...lastBracket]))
        guard let data = slice.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              arr.first?["op"] is String,
              arr.first?["path"] is String else {
            return nil
        }
        return arr
    }

    private static func applyJSONPatch(_ ops: [[String: Any]], to root: inout [String: Any]) -> Bool {
        var changed = false
        for opDict in ops {
            guard let op = (opDict["op"] as? String)?.lowercased(),
                  let rawPath = opDict["path"] as? String else { continue }
            let trimmedPath = rawPath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            guard !trimmedPath.isEmpty else { continue }
            var parts = trimmedPath.split(separator: "/").map {
                String($0).replacingOccurrences(of: "~1", with: "/").replacingOccurrences(of: "~0", with: "~")
            }
            if parts.first == "stat_data" {
                parts.removeFirst()
            }
            let tokens = parts.map { PathToken.from($0) }
            guard !tokens.isEmpty else { continue }

            switch op {
            case "replace", "add":
                if let val = opDict["value"] {
                    let existing = getValue(at: tokens, in: root)
                    if var existingArr = existing as? [Any], existingArr.count == 2, existingArr[1] is String, !(val is [Any]) {
                        existingArr[0] = val
                        setValue(existingArr, at: tokens, in: &root)
                    } else {
                        setValue(val, at: tokens, in: &root)
                    }
                    changed = true
                }
            case "remove":
                removeValue(at: tokens, in: &root)
                changed = true
            default:
                break
            }
        }
        return changed
    }

    // MARK: - Loose JSON & Simple YAML Parser (for [InitVar])

    static func parseObjectFromLooseJSONOrYAML(_ raw: String) -> [String: Any]? {
        let stripped = stripCodeFences(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !stripped.isEmpty else { return nil }

        // 1. Try loose JSON ONLY when it's actually a JSON document (or parses to a non-empty object),
        //    so inline `{}` inside a YAML `[InitVar]` entry NEVER short-circuits the YAML parser!
        let noComments = stripJSComments(stripped).trimmingCharacters(in: .whitespacesAndNewlines)
        if noComments.hasPrefix("{"),
           let lastBrace = noComments.lastIndex(of: "}") {
            let candidate = removeTrailingCommas(String(noComments[noComments.startIndex...lastBrace]))
            if let data = candidate.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               !obj.isEmpty {
                return obj
            }
        }

        // 2. Indented YAML key-value parser (common in 2025/2026 MVU [InitVar] entries)
        let yamlResult = parseSimpleYAMLObject(stripped)
        if !yamlResult.isEmpty {
            return yamlResult
        }

        // 3. Final fallback: JSON object embedded inside surrounding prose
        if let firstBrace = noComments.firstIndex(of: "{"),
           let lastBrace = noComments.lastIndex(of: "}"),
           firstBrace < lastBrace {
            let candidate = removeTrailingCommas(String(noComments[firstBrace...lastBrace]))
            if let data = candidate.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               !obj.isEmpty {
                return obj
            }
        }
        return nil
    }

    private static func parseSimpleYAMLObject(_ text: String) -> [String: Any] {
        let rawLines = text.components(separatedBy: .newlines)
        var lines: [(indent: Int, content: String)] = []
        for line in rawLines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") || trimmed.hasPrefix("//") || trimmed == "---" { continue }
            let indent = line.prefix(while: { $0 == " " || $0 == "\t" }).reduce(0) { acc, ch in acc + (ch == "\t" ? 2 : 1) }
            lines.append((indent, trimmed))
        }
        var index = 0
        return parseYAMLBlock(lines: lines, index: &index, baseIndent: lines.first?.indent ?? 0)
    }

    private static func parseYAMLBlock(lines: [(indent: Int, content: String)], index: inout Int, baseIndent: Int) -> [String: Any] {
        var dict: [String: Any] = [:]
        while index < lines.count {
            let item = lines[index]
            if item.indent < baseIndent { break }
            if item.indent > baseIndent {
                index += 1
                continue
            }
            guard !item.content.hasPrefix("- "),
                  let colonIdx = item.content.firstIndex(of: ":") else {
                index += 1
                continue
            }
            let rawKey = String(item.content[..<colonIdx]).trimmingCharacters(in: CharacterSet(charactersIn: " \"'"))
            let rest = String(item.content[item.content.index(after: colonIdx)...]).trimmingCharacters(in: .whitespaces)
            index += 1
            guard !rawKey.isEmpty else { continue }

            if !rest.isEmpty {
                dict[rawKey] = parseJSValue(stripInlineYAMLComment(rest))
            } else if index < lines.count && lines[index].indent > item.indent {
                let childIndent = lines[index].indent
                if lines[index].content.hasPrefix("- ") {
                    var arr: [Any] = []
                    while index < lines.count && lines[index].indent >= childIndent {
                        if lines[index].indent == childIndent && lines[index].content.hasPrefix("- ") {
                            let valStr = String(lines[index].content.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                            arr.append(parseJSValue(stripInlineYAMLComment(valStr)))
                        }
                        index += 1
                    }
                    dict[rawKey] = arr
                } else {
                    dict[rawKey] = parseYAMLBlock(lines: lines, index: &index, baseIndent: childIndent)
                }
            } else {
                dict[rawKey] = ""
            }
        }
        return dict
    }

    private static func stripInlineYAMLComment(_ s: String) -> String {
        var inSingle = false
        var inDouble = false
        let chars = Array(s)
        for i in 0..<chars.count {
            let ch = chars[i]
            if ch == "'" && !inDouble { inSingle.toggle() }
            else if ch == "\"" && !inSingle { inDouble.toggle() }
            else if ch == "#" && !inSingle && !inDouble && (i == 0 || chars[i - 1] == " ") {
                return String(chars[0..<i]).trimmingCharacters(in: .whitespaces)
            }
        }
        return s
    }

    // MARK: - Path & Tree Mutation Helpers

    private enum PathToken {
        case key(String)
        case index(Int)

        static func from(_ raw: String) -> PathToken {
            if let idx = Int(raw), idx >= 0 {
                return .index(idx)
            }
            return .key(raw)
        }
    }

    private static func tokenizePath(_ path: String) -> [PathToken] {
        var tokens: [PathToken] = []
        var current = ""
        let chars = Array(path)
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if ch == "." {
                if !current.isEmpty {
                    tokens.append(.key(current))
                    current = ""
                }
                i += 1
            } else if ch == "[" {
                if !current.isEmpty {
                    tokens.append(.key(current))
                    current = ""
                }
                i += 1
                var bracket = ""
                while i < chars.count && chars[i] != "]" {
                    bracket.append(chars[i])
                    i += 1
                }
                if i < chars.count && chars[i] == "]" { i += 1 }
                let cleaned = bracket.trimmingCharacters(in: CharacterSet(charactersIn: " \"'"))
                if !cleaned.isEmpty {
                    tokens.append(PathToken.from(cleaned))
                }
            } else {
                current.append(ch)
                i += 1
            }
        }
        if !current.isEmpty {
            tokens.append(.key(current))
        }
        return tokens
    }

    private static func getValue(at tokens: [PathToken], in root: Any) -> Any? {
        var cursor: Any = root
        for token in tokens {
            switch token {
            case .key(let k):
                guard let dict = cursor as? [String: Any], let next = dict[k] else { return nil }
                cursor = next
            case .index(let idx):
                guard let arr = cursor as? [Any], arr.indices.contains(idx) else { return nil }
                cursor = arr[idx]
            }
        }
        return cursor
    }

    private static func setValue(_ value: Any, at tokens: [PathToken], in root: inout [String: Any]) {
        guard !tokens.isEmpty else { return }
        if let updated = setValueRecursive(value, tokens: tokens, depth: 0, current: root) as? [String: Any] {
            root = updated
        }
    }

    private static func setValueRecursive(_ value: Any, tokens: [PathToken], depth: Int, current: Any?) -> Any {
        guard depth < tokens.count else { return value }
        let token = tokens[depth]
        let isLast = (depth == tokens.count - 1)
        switch token {
        case .key(let k):
            var dict = (current as? [String: Any]) ?? [:]
            dict[k] = isLast ? value : setValueRecursive(value, tokens: tokens, depth: depth + 1, current: dict[k])
            return dict
        case .index(let idx):
            var arr = (current as? [Any]) ?? []
            while arr.count <= idx { arr.append(NSNull()) }
            arr[idx] = isLast ? value : setValueRecursive(value, tokens: tokens, depth: depth + 1, current: arr[idx])
            return arr
        }
    }

    private static func removeValue(at tokens: [PathToken], in root: inout [String: Any]) {
        guard !tokens.isEmpty else { return }
        if let updated = removeValueRecursive(tokens: tokens, depth: 0, current: root) as? [String: Any] {
            root = updated
        }
    }

    private static func removeValueRecursive(tokens: [PathToken], depth: Int, current: Any?) -> Any {
        guard depth < tokens.count, let cur = current else { return current ?? [:] }
        let token = tokens[depth]
        let isLast = (depth == tokens.count - 1)
        switch token {
        case .key(let k):
            guard var dict = cur as? [String: Any] else { return cur }
            if isLast {
                dict.removeValue(forKey: k)
            } else if let child = dict[k] {
                dict[k] = removeValueRecursive(tokens: tokens, depth: depth + 1, current: child)
            }
            return dict
        case .index(let idx):
            guard var arr = cur as? [Any], arr.indices.contains(idx) else { return cur }
            if isLast {
                arr.remove(at: idx)
            } else {
                arr[idx] = removeValueRecursive(tokens: tokens, depth: depth + 1, current: arr[idx])
            }
            return arr
        }
    }

    private static func deepMerge(base: [String: Any], overlay: [String: Any]) -> [String: Any] {
        var result = base
        for (k, v) in overlay {
            if let existingDict = result[k] as? [String: Any], let newDict = v as? [String: Any] {
                result[k] = deepMerge(base: existingDict, overlay: newDict)
            } else {
                result[k] = v
            }
        }
        return result
    }

    // MARK: - JS Literal & Argument Parsing Helpers

    private static func findMatchingParen(in chars: [Character], from start: Int) -> Int? {
        var depth = 1
        var inSingle = false
        var inDouble = false
        var inTemplate = false
        var escaped = false
        var i = start
        while i < chars.count {
            let ch = chars[i]
            if escaped {
                escaped = false
                i += 1
                continue
            }
            if (inSingle || inDouble || inTemplate) && ch == "\\" {
                escaped = true
                i += 1
                continue
            }
            if !inDouble && !inTemplate && ch == "'" { inSingle.toggle() }
            else if !inSingle && !inTemplate && ch == "\"" { inDouble.toggle() }
            else if !inSingle && !inDouble && ch == "`" { inTemplate.toggle() }
            else if !inSingle && !inDouble && !inTemplate {
                if ch == "(" { depth += 1 }
                else if ch == ")" {
                    depth -= 1
                    if depth == 0 { return i }
                }
            }
            i += 1
        }
        return nil
    }

    private static func splitTopLevelArguments(_ slice: String) -> [String] {
        var parts: [String] = []
        var current = ""
        var paren = 0
        var brace = 0
        var bracket = 0
        var inSingle = false
        var inDouble = false
        var inTemplate = false
        var escaped = false

        for ch in slice {
            if escaped {
                current.append(ch)
                escaped = false
                continue
            }
            if (inSingle || inDouble || inTemplate) && ch == "\\" {
                current.append(ch)
                escaped = true
                continue
            }
            if !inDouble && !inTemplate && ch == "'" { inSingle.toggle() }
            else if !inSingle && !inTemplate && ch == "\"" { inDouble.toggle() }
            else if !inSingle && !inDouble && ch == "`" { inTemplate.toggle() }
            else if !inSingle && !inDouble && !inTemplate {
                if ch == "(" { paren += 1 }
                else if ch == ")" { paren = max(0, paren - 1) }
                else if ch == "{" { brace += 1 }
                else if ch == "}" { brace = max(0, brace - 1) }
                else if ch == "[" { bracket += 1 }
                else if ch == "]" { bracket = max(0, bracket - 1) }
                else if ch == "," && paren == 0 && brace == 0 && bracket == 0 {
                    let trimmed = current.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty { parts.append(trimmed) }
                    current = ""
                    continue
                }
            }
            current.append(ch)
        }
        let tail = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if !tail.isEmpty { parts.append(tail) }
        return parts
    }

    private static func parseJSValue(_ raw: String) -> Any {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "" }
        if trimmed == "true" { return true }
        if trimmed == "false" { return false }
        if trimmed == "null" || trimmed == "undefined" { return NSNull() }
        if let intVal = Int(trimmed) { return intVal }
        if let dblVal = Double(trimmed) { return normalizedNumber(dblVal) }

        if (trimmed.hasPrefix("'") && trimmed.hasSuffix("'") && trimmed.count >= 2)
            || (trimmed.hasPrefix("\"") && trimmed.hasSuffix("\"") && trimmed.count >= 2)
            || (trimmed.hasPrefix("`") && trimmed.hasSuffix("`") && trimmed.count >= 2) {
            let inner = String(trimmed.dropFirst().dropLast())
            return inner
                .replacingOccurrences(of: "\\n", with: "\n")
                .replacingOccurrences(of: "\\'", with: "'")
                .replacingOccurrences(of: "\\\"", with: "\"")
        }

        if (trimmed.hasPrefix("{") && trimmed.hasSuffix("}")) || (trimmed.hasPrefix("[") && trimmed.hasSuffix("]")) {
            let cleaned = removeTrailingCommas(trimmed)
            if let data = cleaned.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) {
                return obj
            }
        }
        return trimmed
    }

    private static func stripCodeFences(_ raw: String) -> String {
        raw.replacingOccurrences(of: "```[a-zA-Z0-9_-]*\\s*\\n?", with: "", options: .regularExpression)
            .replacingOccurrences(of: "```", with: "")
    }

    private static func stripJSComments(_ raw: String) -> String {
        var out = ""
        out.reserveCapacity(raw.count)
        let chars = Array(raw)
        var i = 0
        var inSingle = false
        var inDouble = false
        var escaped = false
        while i < chars.count {
            let ch = chars[i]
            if escaped {
                out.append(ch)
                escaped = false
                i += 1
                continue
            }
            if (inSingle || inDouble) && ch == "\\" {
                out.append(ch)
                escaped = true
                i += 1
                continue
            }
            if !inDouble && ch == "'" {
                inSingle.toggle()
                out.append(ch)
                i += 1
                continue
            }
            if !inSingle && ch == "\"" {
                inDouble.toggle()
                out.append(ch)
                i += 1
                continue
            }
            if !inSingle && !inDouble && ch == "/" && i + 1 < chars.count {
                if chars[i + 1] == "/" {
                    while i < chars.count && chars[i] != "\n" { i += 1 }
                    continue
                }
                if chars[i + 1] == "*" {
                    i += 2
                    while i + 1 < chars.count && !(chars[i] == "*" && chars[i + 1] == "/") { i += 1 }
                    i = min(chars.count, i + 2)
                    continue
                }
            }
            out.append(ch)
            i += 1
        }
        return out
    }

    private static func removeTrailingCommas(_ raw: String) -> String {
        raw.replacingOccurrences(of: ",\\s*([}\\]])", with: "$1", options: .regularExpression)
    }

    private static func toDouble(_ value: Any?) -> Double? {
        if let n = value as? NSNumber, !(value is Bool) { return n.doubleValue }
        if let i = value as? Int { return Double(i) }
        if let d = value as? Double { return d }
        if let s = value as? String { return Double(s.trimmingCharacters(in: .whitespacesAndNewlines)) }
        return nil
    }

    private static func normalizedNumber(_ d: Double) -> Any {
        if d.rounded() == d && d >= Double(Int.min) && d <= Double(Int.max) {
            return Int(d)
        }
        return d
    }

    private static func looselyEqual(_ lhs: Any, _ rhs: Any) -> Bool {
        if let l = toDouble(lhs), let r = toDouble(rhs) { return abs(l - r) < 1e-6 }
        return stringifyValue(lhs) == stringifyValue(rhs)
    }

    private static func stringifyValue(_ value: Any) -> String {
        if let arr = value as? [Any], arr.count == 2, arr[1] is String {
            return stringifyValue(arr[0])
        }
        if let s = value as? String { return s }
        if let b = value as? Bool { return b ? "true" : "false" }
        if let n = value as? NSNumber { return n.stringValue }
        if JSONSerialization.isValidJSONObject(value),
           let data = try? JSONSerialization.data(withJSONObject: value),
           let str = String(data: data, encoding: .utf8) {
            return str
        }
        return "\(value)"
    }
}
