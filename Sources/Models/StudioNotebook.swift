import Foundation

enum StudioMode: String, Codable, CaseIterable, Sendable {
    case card, search

    var title: String { self == .card ? "联网制卡" : "联网搜索" }
    var icon: String { self == .card ? "person.text.rectangle" : "globe.asia.australia" }
    var contextLimit: Int { self == .card ? 12 : 3 }
}

struct StudioPreset: Identifiable, Codable, Sendable {
    var id = UUID()
    var name = ""
    var instructions = ""

    static func copyText(from preset: ChatPreset) -> StudioPreset {
        let text = preset.promptBlocks
            .filter { $0.isEnabled && !$0.kind.isDynamicMarker }
            .map { $0.content.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n\n")
        return StudioPreset(name: preset.name, instructions: text)
    }
}

struct SearchTurn: Identifiable, Codable, Sendable {
    var id = UUID()
    let question: String
    var answer = ""
    var status = "正在连接…"
    var activity: [String] = []
    var pages: [URL] = []
    var complete = false
    var presetName: String?
}

// Never copy connection credentials, custom headers or the full endpoint URL into history.
struct StudioOptions: Codable, Sendable {
    var connectionID: UUID?
    var host: String?
    var model = ""
    var deepSeekTools = false
    var presetID: UUID?

    mutating func select(_ connection: APIConnection) {
        connectionID = connection.id
        host = try? connection.chatURL().host?.lowercased()
        model = connection.resolvedModel(connection.modelName)
        deepSeekTools = connection.isOfficialDeepSeek
    }

    func matches(_ connection: APIConnection) -> Bool {
        connection.id == connectionID && host == (try? connection.chatURL().host?.lowercased())
    }
}

struct StudioConversation: Identifiable, Codable, Sendable {
    var id = UUID()
    let mode: StudioMode
    var options = StudioOptions()
    var name = ""
    var draft = ""
    var turns: [SearchTurn] = []
    var updatedAt = Date()

    var title: String {
        if !name.isEmpty { return name }
        let first = turns.first?.question ?? draft
        let line = first.split(whereSeparator: \.isNewline).first ?? ""
        return line.isEmpty ? mode.title : String(line.prefix(40))
    }

    var hasContent: Bool {
        !turns.isEmpty || !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func contains(_ term: String) -> Bool {
        term.isEmpty || title.localizedCaseInsensitiveContains(term) || draft.localizedCaseInsensitiveContains(term)
            || turns.contains { $0.question.localizedCaseInsensitiveContains(term) || $0.answer.localizedCaseInsensitiveContains(term) }
    }
}

struct StudioNotebook: Codable, Sendable {
    var presets: [StudioPreset] = []
    private(set) var conversations: [StudioConversation] = []
    private var selected: [String: UUID] = [:]
    private var defaults: [String: StudioOptions] = [:]

    func fresh(_ mode: StudioMode, connections: [APIConnection]) -> StudioConversation {
        var options = defaults[mode.rawValue] ?? StudioOptions()
        if !connections.contains(where: options.matches),
           let connection = connections.first(where: \.isOfficialDeepSeek) ?? connections.first {
            options.select(connection)
        }
        return StudioConversation(mode: mode, options: options)
    }

    func current(_ mode: StudioMode) -> StudioConversation? {
        guard let id = selected[mode.rawValue] else { return nil }
        return conversations.first { $0.id == id && $0.mode == mode }
    }

    // An empty composer remembers preferences, but never creates a blank history row.
    mutating func save(_ chat: StudioConversation, streaming: Bool = false) {
        let key = chat.mode.rawValue
        defaults[key] = chat.options
        selected[key] = chat.hasContent ? chat.id : nil
        let index = conversations.firstIndex { $0.id == chat.id }
        guard chat.hasContent else {
            if let index { conversations.remove(at: index) }
            return
        }
        var snapshot = chat
        if streaming, let last = snapshot.turns.indices.last, !snapshot.turns[last].complete {
            snapshot.turns[last].status = "生成已中断，可重新编辑后发送"
        }
        if let index { conversations[index] = snapshot }
        else { conversations.append(snapshot) }
    }

    mutating func rename(_ id: UUID, to title: String) {
        guard let index = conversations.firstIndex(where: { $0.id == id }) else { return }
        conversations[index].name = title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    mutating func remove(_ chat: StudioConversation) {
        conversations.removeAll { $0.id == chat.id }
        if selected[chat.mode.rawValue] == chat.id {
            selected[chat.mode.rawValue] = conversations.filter { $0.mode == chat.mode }.max { $0.updatedAt < $1.updatedAt }?.id
        }
    }

    mutating func upsert(_ preset: StudioPreset) {
        presets.removeAll { $0.id == preset.id }
        presets.insert(preset, at: 0)
    }

    mutating func removePreset(_ id: UUID) {
        presets.removeAll { $0.id == id }
        for index in conversations.indices where conversations[index].options.presetID == id {
            conversations[index].options.presetID = nil
        }
        for key in defaults.keys where defaults[key]?.presetID == id {
            defaults[key]?.presetID = nil
        }
    }
}
