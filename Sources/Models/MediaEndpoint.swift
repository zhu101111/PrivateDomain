import Foundation

enum MediaKind: String, Codable, CaseIterable, Sendable {
    case speech, image

    var title: String { self == .speech ? "语音" : "生图" }
    var icon: String { self == .speech ? "waveform" : "photo.artframe" }
    var action: String { self == .speech ? "生成语音" : "生成图片" }
    var sample: String {
        self == .speech ? "晚上好，欢迎来到雾港。" : "清晨的海边灯塔，薄雾与细浪，水彩插画"
    }
}

enum MediaTemplate: String, CaseIterable, Identifiable {
    case siliconFlow, compatible, local, custom
    var id: String { rawValue }

    func title(_ kind: MediaKind) -> String {
        switch self {
        case .siliconFlow: return "硅基流动"
        case .compatible: return "OpenAI 兼容"
        case .local: return kind == .speech ? "GPT-SoVITS" : "SD WebUI"
        case .custom: return "自定义接口"
        }
    }

    func detail(_ kind: MediaKind) -> String {
        switch self {
        case .siliconFlow: return kind == .speech ? "CosyVoice2 · 自定义音色 ID" : "Kolors · 场景插画"
        case .compatible: return kind == .speech ? "/v1/audio/speech" : "/v1/images/generations"
        case .local: return kind == .speech ? "服务端参考音频路径 · WAV" : "文生图 · /sdapi/v1/txt2img"
        case .custom: return "自定义地址、请求头、参数和返回字段"
        }
    }

    func make(_ kind: MediaKind) -> MediaEndpoint {
        var item = MediaEndpoint(kind: kind, name: title(kind) + " · " + kind.title)
        switch (self, kind) {
        case (.siliconFlow, .speech):
            item.url = "https://api.siliconflow.cn/v1/audio/speech"
            item.model = "FunAudioLLM/CosyVoice2-0.5B"
            item.voice = "FunAudioLLM/CosyVoice2-0.5B:alex"
            item.parameters = MediaTemplate.compatible.make(.speech).parameters
        case (.siliconFlow, .image):
            item.url = "https://api.siliconflow.cn/v1/images/generations"
            item.model = "Kwai-Kolors/Kolors"
            item.parameters = """
            {
              "model": "{{model}}",
              "prompt": "{{prompt}}",
              "image_size": "{{size}}"
            }
            """
            item.responsePath = "images[0].url"
        case (.compatible, .speech):
            item.url = "https://api.openai.com/v1/audio/speech"
            item.model = "gpt-4o-mini-tts"
            item.voice = "alloy"
            item.parameters = """
            {
              "model": "{{model}}",
              "input": "{{text}}",
              "voice": "{{voice}}",
              "response_format": "mp3"
            }
            """
        case (.compatible, .image):
            item.url = "https://api.openai.com/v1/images/generations"
            item.model = "gpt-image-2.6-flare"
            item.parameters = """
            {
              "model": "{{model}}",
              "prompt": "{{prompt}}",
              "size": "{{size}}",
              "n": 1
            }
            """
        case (.local, .speech):
            item.headers = "{}"
            item.url = "http://192.168.1.2:9880/tts"
            item.parameters = """
            {
              "text": "{{text}}",
              "text_lang": "zh",
              "ref_audio_path": "{{voice}}",
              "prompt_lang": "zh",
              "prompt_text": "",
              "media_type": "wav",
              "streaming_mode": false
            }
            """
        case (.local, .image):
            item.headers = "{}"
            item.url = "http://192.168.1.2:7860/sdapi/v1/txt2img"
            item.parameters = """
            {
              "prompt": "{{prompt}}",
              "width": 768,
              "height": 768,
              "steps": 24,
              "batch_size": 1
            }
            """
            item.responsePath = "images[0]"
        case (.custom, .speech):
            item.parameters = "{\n  \"text\": \"{{text}}\",\n  \"voice\": \"{{voice}}\"\n}"
        case (.custom, .image):
            item.parameters = "{\n  \"prompt\": \"{{prompt}}\"\n}"
        }
        return item
    }
}

struct MediaEndpoint: Identifiable, Codable, Equatable, Sendable {
    enum Method: String, Codable, CaseIterable, Sendable {
        case post = "POST", get = "GET", put = "PUT", form = "POST 表单"
    }
    var id = UUID()
    var kind: MediaKind
    var name: String
    var url = ""
    var key = ""
    var model = ""
    var modelListURL = ""
    var imageModels: [ImageModelOption] = []
    var explicitImageModel = false
    var useGeminiImage = false
    var voice = ""
    var size = "1024x1024"
    var method: Method = .post
    var headers = #"{"Authorization":"Bearer {{key}}"}"#
    var parameters = "{}"
    var responsePath = ""
    var taskIDPath = "id"
    var pollURL = ""
    var statusPath = "status"
    var characterVoices: [String: String] = [:]

    func voice(for characterID: UUID?) -> String {
        characterID.flatMap { characterVoices[$0.uuidString] } ?? voice
    }

    mutating func setVoice(_ value: String, for characterID: UUID) {
        let name = value.trimmingCharacters(in: .whitespacesAndNewlines)
        characterVoices[characterID.uuidString] = name.isEmpty || name == voice ? nil : name
    }

    var usesVoice: Bool { parameters.contains("{{voice}}") || url.contains("{{voice}}") }
    var usesSize: Bool { parameters.contains("{{size}}") }
    var usesModel: Bool { parameters.contains("{{model}}") || url.contains("{{model}}") }
    var activeModel: String {
        usesModel || (kind == .image && explicitImageModel) ? model.trimmingCharacters(in: .whitespacesAndNewlines) : ""
    }
    var isWebUI: Bool {
        guard kind == .image, let path = URLComponents(string: url.trimmingCharacters(in: .whitespacesAndNewlines))?.path else { return false }
        let normalized = path.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return normalized.hasSuffix("sdapi/v1/txt2img") || normalized.hasSuffix("sdapi/v1/img2img")
    }

    mutating func chooseImageModel(_ id: String) {
        guard kind == .image else { return }
        model = id.trimmingCharacters(in: .whitespacesAndNewlines)
        explicitImageModel = !model.isEmpty
    }
}

extension MediaEndpoint {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(kind: try c.decode(MediaKind.self, forKey: .kind), name: try c.decode(String.self, forKey: .name))
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        url = try c.decodeIfPresent(String.self, forKey: .url) ?? ""
        key = try c.decodeIfPresent(String.self, forKey: .key) ?? ""
        model = try c.decodeIfPresent(String.self, forKey: .model) ?? ""
        modelListURL = try c.decodeIfPresent(String.self, forKey: .modelListURL) ?? ""
        imageModels = try c.decodeIfPresent([ImageModelOption].self, forKey: .imageModels) ?? []
        explicitImageModel = try c.decodeIfPresent(Bool.self, forKey: .explicitImageModel) ?? false
        useGeminiImage = try c.decodeIfPresent(Bool.self, forKey: .useGeminiImage) ?? false
        voice = try c.decodeIfPresent(String.self, forKey: .voice) ?? ""
        size = try c.decodeIfPresent(String.self, forKey: .size) ?? "1024x1024"
        method = try c.decodeIfPresent(Method.self, forKey: .method) ?? .post
        headers = try c.decodeIfPresent(String.self, forKey: .headers) ?? "{}"
        parameters = try c.decodeIfPresent(String.self, forKey: .parameters) ?? "{}"
        responsePath = try c.decodeIfPresent(String.self, forKey: .responsePath) ?? ""
        taskIDPath = try c.decodeIfPresent(String.self, forKey: .taskIDPath) ?? "id"
        pollURL = try c.decodeIfPresent(String.self, forKey: .pollURL) ?? ""
        statusPath = try c.decodeIfPresent(String.self, forKey: .statusPath) ?? "status"
        characterVoices = try c.decodeIfPresent([String: String].self, forKey: .characterVoices) ?? [:]
    }
}

struct MediaServices: Codable, Equatable, Sendable {
    private(set) var endpoints: [MediaEndpoint] = []
    private var defaults: [String: UUID] = [:]

    init() {}

    func items(_ kind: MediaKind) -> [MediaEndpoint] { endpoints.filter { $0.kind == kind } }

    func selected(_ kind: MediaKind, preferred: UUID? = nil) -> MediaEndpoint? {
        let available = items(kind)
        return available.first { $0.id == preferred }
            ?? available.first { $0.id == defaults[kind.rawValue] }
            ?? available.first
    }

    mutating func save(_ endpoint: MediaEndpoint, asDefault: Bool = false) {
        if let index = endpoints.firstIndex(where: { $0.id == endpoint.id }) {
            endpoints[index] = endpoint
        } else {
            endpoints.append(endpoint)
        }
        if asDefault || defaults[endpoint.kind.rawValue] == nil {
            defaults[endpoint.kind.rawValue] = endpoint.id
        }
    }

    mutating func delete(_ endpoint: MediaEndpoint) {
        endpoints.removeAll { $0.id == endpoint.id }
        if defaults[endpoint.kind.rawValue] == endpoint.id {
            defaults[endpoint.kind.rawValue] = items(endpoint.kind).first?.id
        }
    }
}

extension MediaServices {
    // A newer provider or method must not make the user's existing chats unreadable.
    private struct Entry: Decodable {
        let value: MediaEndpoint?
        init(from decoder: Decoder) throws { value = try? MediaEndpoint(from: decoder) }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let records = try c.decodeIfPresent([Entry].self, forKey: .endpoints) ?? []
        var seen = Set<UUID>()
        endpoints = records.compactMap(\.value).filter { seen.insert($0.id).inserted }
        defaults = try c.decodeIfPresent([String: UUID].self, forKey: .defaults) ?? [:]
    }
}

struct MediaDraft: Identifiable {
    let id = UUID()
    let kind: MediaKind
    var text = ""
    var characterID: UUID?
    var target: SceneTarget?

    static func scene(_ message: ChatMessage, displayed: String) -> MediaDraft {
        let facts = visibleText(message.stateDigest)
        let scene = facts.isEmpty ? visibleText(displayed) : facts
        let prompt = scene.isEmpty ? "" : """
        根据以下场景绘制一幅叙事插画。用人物的动作和位置、周围环境与光线表现这一刻，保持场景中已有的人物关系。画面不加文字、对白框或界面。

        \(scene)
        """
        return MediaDraft(kind: .image, text: prompt, characterID: message.speakerCharacterId,
                          target: SceneTarget(message))
    }

    static func visibleText(_ text: String) -> String {
        let visible = RegexEngine.extractThinking(from: text).visibleContent
        return AutoContinueMerger.stripHTMLForStoryContext(RegexEngine.storyDisplay(visible))
            .replacingOccurrences(of: #"</?[A-Za-z][^>]*>"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct SceneTarget {
    let messageID: UUID
    let candidate: Int
    let content: String

    init(_ message: ChatMessage) {
        messageID = message.id
        candidate = message.currentSwipeIndex
        content = message.content
    }

    func matches(_ message: ChatMessage) -> Bool {
        message.id == messageID && message.currentSwipeIndex == candidate && message.content == content
    }
}
