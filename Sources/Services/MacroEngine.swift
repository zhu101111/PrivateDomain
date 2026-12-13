import Foundation

struct MacroContext: Sendable {
    var charName: String
    var userName: String
    var personaDescription: String
    var charDescription: String
    var charPersonality: String
    var scenario: String
    var lastMessage: String
    var lastUserMessage: String
    var lastCharMessage: String
    var chatVariables: [String: String]
    var globalVariables: [String: String]
    var lastMessageIndex: Int
    var referenceDate: Date

    init(
        charName: String,
        userName: String,
        personaDescription: String = "",
        charDescription: String = "",
        charPersonality: String = "",
        scenario: String = "",
        lastMessage: String = "",
        lastUserMessage: String = "",
        lastCharMessage: String = "",
        chatVariables: [String: String] = [:],
        globalVariables: [String: String] = [:],
        lastMessageIndex: Int = 0,
        referenceDate: Date = Date()
    ) {
        self.charName = charName
        self.userName = userName
        self.personaDescription = personaDescription
        self.charDescription = charDescription
        self.charPersonality = charPersonality
        self.scenario = scenario
        self.lastMessage = lastMessage
        self.lastUserMessage = lastUserMessage
        self.lastCharMessage = lastCharMessage
        self.chatVariables = chatVariables
        self.globalVariables = globalVariables
        self.lastMessageIndex = lastMessageIndex
        self.referenceDate = referenceDate
    }
}

enum MacroEngine {
    /// Expands Tavo & SillyTavern macros (e.g. `{{char}}`, `{{user}}`, `{{setvar::k::v}}`, `{{getvar::k}}`, `{{addvar::k::n}}`, `{{roll::1d20}}`, `{{random::a::b}}`).
    static func render(_ input: String, context: inout MacroContext) -> String {
        guard input.contains("{{") || input.contains("<USER>") || input.contains("<BOT>") else {
            return input
        }

        let text = input
            .replacingOccurrences(of: "<USER>", with: context.userName, options: .caseInsensitive)
            .replacingOccurrences(of: "<BOT>", with: context.charName, options: .caseInsensitive)

        guard let regex = try? NSRegularExpression(pattern: "\\{\\{([^{}]+)\\}\\}", options: []) else {
            return text
        }

        let nsText = text as NSString
        let matches = regex.matches(in: text, options: [], range: NSRange(location: 0, length: nsText.length))
        if matches.isEmpty {
            return text
        }

        var result = ""
        var currentIndex = 0

        for match in matches {
            let fullRange = match.range
            if fullRange.location > currentIndex {
                result += nsText.substring(with: NSRange(location: currentIndex, length: fullRange.location - currentIndex))
            }
            let inner = nsText.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
            let replacement = evaluateMacro(inner, context: &context)
            result += replacement
            currentIndex = fullRange.location + fullRange.length
        }

        if currentIndex < nsText.length {
            result += nsText.substring(from: currentIndex)
        }

        return result
    }

    static func renderReadOnly(_ input: String, context: MacroContext) -> String {
        var mutable = context
        return render(input, context: &mutable)
    }

    private static func evaluateMacro(_ expression: String, context: inout MacroContext) -> String {
        // Handle parameterized macros separated by "::"
        if expression.contains("::") {
            let parts = expression.components(separatedBy: "::")
            let command = parts[0].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

            switch command {
            case "setvar":
                if parts.count >= 3 {
                    let key = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
                    let value = parts.dropFirst(2).joined(separator: "::")
                    context.chatVariables[key] = value
                }
                return ""
            case "getvar", "get_chat_variable":
                if parts.count >= 2 {
                    let key = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
                    if let direct = context.chatVariables[key] {
                        return direct
                    }
                    if let statJSON = context.chatVariables["stat_data"] {
                        let stat = MVUEngine.deserializeStatData(statJSON)
                        if let resolved = MVUEngine.resolvePath(key, in: stat) {
                            return resolved
                        }
                    }
                }
                return ""
            case "get_message_variable":
                if parts.count >= 2 {
                    let key = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
                    if let statJSON = context.chatVariables["stat_data"] {
                        let stat = MVUEngine.deserializeStatData(statJSON)
                        if let rawVal = MVUEngine.resolveRawValue(key, in: stat) {
                            return MVUEngine.formatAsCompactJSON(rawVal)
                        }
                    }
                    if let direct = context.chatVariables[key] {
                        return direct
                    }
                }
                return ""
            case "format_message_variable":
                if parts.count >= 2 {
                    let key = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
                    if let statJSON = context.chatVariables["stat_data"] {
                        let stat = MVUEngine.deserializeStatData(statJSON)
                        if let rawVal = MVUEngine.resolveRawValue(key, in: stat) {
                            return MVUEngine.formatAsYAML(rawVal)
                        }
                    }
                    if let direct = context.chatVariables[key] {
                        return direct
                    }
                }
                return ""
            case "addvar":
                if parts.count >= 3 {
                    let key = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
                    let deltaStr = parts[2].trimmingCharacters(in: .whitespacesAndNewlines)
                    let existing = context.chatVariables[key] ?? "0"
                    if let baseNum = Double(existing), let deltaNum = Double(deltaStr) {
                        let sum = baseNum + deltaNum
                        if sum.rounded() == sum {
                            context.chatVariables[key] = String(Int(sum))
                        } else {
                            context.chatVariables[key] = String(format: "%.2f", sum)
                        }
                    } else {
                        context.chatVariables[key] = existing + deltaStr
                    }
                }
                return ""
            case "setglobalvar":
                if parts.count >= 3 {
                    let key = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
                    let value = parts.dropFirst(2).joined(separator: "::")
                    context.globalVariables[key] = value
                }
                return ""
            case "getglobalvar", "get_global_variable":
                if parts.count >= 2 {
                    let key = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
                    return context.globalVariables[key] ?? ""
                }
                return ""
            case "random":
                let choices = Array(parts.dropFirst()).filter { !$0.isEmpty }
                return choices.randomElement() ?? ""
            case "roll":
                if parts.count >= 2 {
                    return rollDice(parts[1])
                }
                return ""
            default:
                break
            }
        }

        let lower = expression.lowercased()
        switch lower {
        case "char", "bot":
            return context.charName
        case "user":
            return context.userName
        case "persona":
            return context.personaDescription
        case "description":
            return context.charDescription
        case "personality":
            return context.charPersonality
        case "scenario":
            return context.scenario
        case "lastmessage":
            return context.lastMessage
        case "lastmessageid":
            return String(context.lastMessageIndex)
        case "lastusermessage":
            return context.lastUserMessage
        case "lastcharmessage":
            return context.lastCharMessage
        case "time":
            let f = DateFormatter()
            f.locale = Locale(identifier: "zh_CN")
            f.dateFormat = "HH:mm"
            return f.string(from: context.referenceDate)
        case "date":
            let f = DateFormatter()
            f.locale = Locale(identifier: "zh_CN")
            f.dateFormat = "yyyy年M月d日"
            return f.string(from: context.referenceDate)
        case "isodate":
            let f = DateFormatter()
            f.dateFormat = "yyyy-MM-dd"
            return f.string(from: context.referenceDate)
        case "isotime":
            let f = DateFormatter()
            f.dateFormat = "HH:mm:ss"
            return f.string(from: context.referenceDate)
        case "weekday":
            let f = DateFormatter()
            f.locale = Locale(identifier: "zh_CN")
            f.dateFormat = "EEEE"
            return f.string(from: context.referenceDate)
        case "newline":
            return "\n"
        default:
            // Preserve unknown macros verbatim
            return "{{\(expression)}}"
        }
    }

    private static func rollDice(_ spec: String) -> String {
        let cleaned = spec.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let parts = cleaned.split(separator: "d", maxSplits: 1)
        if parts.count == 2 {
            let count = max(1, min(20, Int(parts[0]) ?? 1))
            let sides = max(2, min(1000, Int(parts[1]) ?? 20))
            let total = (0..<count).reduce(0) { acc, _ in acc + Int.random(in: 1...sides) }
            return String(total)
        }
        if let maxVal = Int(cleaned), maxVal >= 1 {
            return String(Int.random(in: 1...maxVal))
        }
        return "1"
    }
}
