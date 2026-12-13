import Foundation

struct StudioResearch: Codable {
    var name = ""
    var description = ""
    var personality = ""
    var scenario = ""
    var greeting = ""
    var examples = ""
    var notes = ""
    var pages: [URL] = []
    var images: [URL] = []
    var searched = false
    var byImage = false
    var evidence: String {
        byImage ? "已调用图片搜索" : (searched ? "已联网，未确认以图搜图" : "未检测到联网记录，请核对资料")
    }
    enum Failure: LocalizedError {
        case config, http(Int), format
        var errorDescription: String? {
            switch self {
            case .config: return "请选择使用 HTTPS 的 DeepSeek 连接并配置密钥。"
            case .http(let code): return "请求失败（\(code)）。请检查余额、模型及接口是否支持图片和 deepseek_web_search。"
            case .format: return "回复不完整或角色名不一致，已保留已有内容，请重试。"
            }
        }
    }

    static func request(_ conn: APIConnection, model: String, prompt: String, frames: [Data], search: Bool) throws -> URLRequest {
        let base = LLMClient.normalizedBaseURL(conn.baseURL)
        let endpoint = base.hasSuffix("/chat/completions") ? base : base + "/chat/completions"
        guard let url = URL(string: endpoint), url.scheme == "https", url.host != nil,
              !conn.apiKey.isEmpty, !model.isEmpty else { throw Failure.config }
        var req = URLRequest(url: url, timeoutInterval: 200)
        req.httpMethod = "POST"
        req.setValue("Bearer " + conn.apiKey, forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var parts: [[String:Any]] = [["type":"text","text":prompt]]
        for frame in frames {
            parts.append(["type":"image_url","image_url":["url":"data:image/jpeg;base64," + frame.base64EncodedString()]])
        }
        var payload: [String:Any] = ["model":model, "stream":true, "max_tokens":8192,
            "thinking":["type":"enabled"],
            "messages":[["role":"user","content":parts]]]
        if search { payload["tools"] = [["type":"deepseek_web_search"]] }
        req.httpBody = try JSONSerialization.data(withJSONObject: payload)
        return req
    }

    static func unpack(_ data: Data) throws -> (String, StudioResearch, [URL:String]) {
        typealias Object = [String:Any]
        guard let root = try JSONSerialization.jsonObject(with: data) as? Object,
              let choice = (root["choices"] as? [Object])?.first, let message = choice["message"] as? Object,
              let content = message["content"] as? String else { throw Failure.format }
        var draft = StudioResearch()
        var excerpts: [URL:String] = [:]
        func scan(_ value: Any, depth: Int) {
            guard depth < 16 else { return }
            if let rows = value as? [Any] {
                for row in rows.prefix(100) { scan(row, depth: depth+1) }
            } else if let dict = value as? Object {
                if dict["status"] as? String == "failed" { return }
                let kind = dict["kind"] as? String ?? ""
                if ["image_search","deep_image_search"].contains(kind) || (dict["tool_image_search"] as? Int ?? 0) > 0 { draft.byImage = true }
                if ["search","deep_search"].contains(kind) || (dict["tool_search"] as? Int ?? 0) > 0 ||
                    (dict["web_search_requests"] as? Int ?? 0) > 0 { draft.searched = true }
                if let raw = dict["url"] as? String, let u = StudioItem.web(raw) {
                    if !draft.pages.contains(u), draft.pages.count < 32 { draft.pages.append(u) }
                    let preview = ["title", "snippet", "cited_text", "summary", "description", "content"]
                        .compactMap { dict[$0] as? String }
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { !$0.isEmpty }
                        .joined(separator: " ")
                    if preview.count > (excerpts[u]?.count ?? 0), !preview.isEmpty {
                        excerpts[u] = String(preview.prefix(600))
                    }
                }
                if let raw = dict["image_url"] as? String, let u = StudioItem.web(raw), !draft.images.contains(u), draft.images.count < 20 { draft.images.append(u) }
                for v in dict.values { scan(v, depth: depth+1) }
            }
        }
        for key in ["server_tool_calls","annotations","citations","search_results"] {
            if let value = message[key] { scan(value, depth: 0) }
        }
        if let usage = root["usage"] { scan(usage, depth: 0) }
        return (content, draft, excerpts)
    }

    static func decode(_ data: Data) throws -> StudioResearch {
        let parsed = try unpack(data)
        let content = parsed.0
        var draft = parsed.1
        typealias Object = [String:Any]
        let json = LLMClient.extractJSONObjectString(from: content)
        guard let fields = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? Object,
              let name = fields["name"] as? String, !name.isEmpty,
              let bio = fields["description"] as? String, !bio.isEmpty else { throw Failure.format }
        draft.name = name
        draft.description = bio
        draft.personality = fields["personality"] as? String ?? ""
        draft.scenario = fields["scenario"] as? String ?? ""
        draft.greeting = fields["greeting"] as? String ?? ""
        draft.examples = fields["examples"] as? String ?? ""
        draft.notes = fields["notes"] as? String ?? ""
        return draft
    }
}
