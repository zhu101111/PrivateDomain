import Foundation

/// Create a fresh, editable card. Never import tools, scripts, system instructions or IDs from a reply.
enum StudioCardDraft {
    private static let fields = [
        "姓名": "name", "名字": "name", "角色名": "name", "设定": "description", "角色设定": "description",
        "性格": "personality", "情景": "scenario", "情景背景": "scenario", "开场白": "first_mes",
        "对话示例": "mes_example", "示例对话": "mes_example", "标签": "tags", "备注": "creator_notes"
    ]

    static func make(from answer: String) -> CharacterCard {
        let json = LLMClient.extractJSONObjectString(from: answer)
        var values: [String: Any] = [:]
        if let root = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any] {
            let data = root["data"] as? [String: Any] ?? root
            for key in Array(fields.values) + ["alternate_greetings", "greeting", "char_name", "char_persona"] {
                if let value = data[key] as? String { values[key] = value }
                else if let list = data[key] as? [String] { values[key] = list }
            }
        } else {
            values = sections(in: answer)
        }
        if let tags = values["tags"] as? String {
            values["tags"] = tags.components(separatedBy: CharacterSet(charactersIn: ",，、"))
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        }
        if let card = try? TavernFormatParser.parseCharacterCardDict(values, fallbackName: "", sourceFormat: "studio").character,
           !card.description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return card
        }
        return CharacterCard(name: values["name"] as? String ?? "", description: answer, sourceSpec: .v3, sourceFormat: "studio")
    }

    private static func sections(in text: String) -> [String: String] {
        var values: [String: String] = [:]
        let decoration = CharacterSet(charactersIn: "*# 【】\t")
        var key: String?
        for line in text.components(separatedBy: .newlines) {
            let parts = line.split(maxSplits: 1, omittingEmptySubsequences: false) { $0 == "：" || $0 == ":" }
            if let heading = parts.first, let field = fields[heading.trimmingCharacters(in: decoration)],
               parts.count == 2 || line.hasPrefix("#") || line.hasPrefix("**") {
                key = field
                values[field] = parts.count == 2 ? parts[1].trimmingCharacters(in: decoration) : ""
            } else if let key {
                values[key, default: ""] += "\n" + line
            }
        }
        return values.mapValues { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    }
}
