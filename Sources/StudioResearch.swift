import Foundation

struct StudioResearch: Codable {
    var pages: [URL] = []
    var images: [URL] = []
    var searched = false
    var byImage = false
    var evidence: String {
        byImage ? "已调用图片搜索" : (searched ? "已检测到联网查询" : "未检测到联网记录，请核对资料")
    }
    enum Failure: LocalizedError {
        case config, http(Int), format
        var errorDescription: String? {
            switch self {
            case .config: return "请检查 HTTPS 地址、模型和密钥。"
            case .http(let code): return "请求失败（\(code)）。请检查余额、模型及搜索模式。"
            case .format: return "搜索回复不完整，请重试。"
            }
        }
    }

    static func request(_ conn: APIConnection, model: String, prompt: String, deepSeekTools: Bool? = nil) throws -> URLRequest {
        let url = try conn.chatURL()
        let key = conn.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolved = conn.resolvedModel(model)
        let tools = deepSeekTools ?? conn.isOfficialDeepSeek
        guard url.scheme?.lowercased() == "https", !resolved.isEmpty,
              !conn.isOfficialDeepSeek || !key.isEmpty else { throw Failure.config }
        var req = URLRequest(url: url, timeoutInterval: 200)
        req.httpMethod = "POST"
        if !key.isEmpty { req.setValue("Bearer " + key, forHTTPHeaderField: "Authorization") }
        for (field, value) in conn.customHeaders { req.setValue(value, forHTTPHeaderField: field) }
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var payload: [String:Any] = ["model":resolved, "stream":tools,
            "messages":[["role":"user","content":"请联网搜索并根据可靠来源直接回答以下问题，说明不确定之处并注明出处。\n" + prompt]]]
        if tools {
            payload["tools"] = [["type":"deepseek_web_search"]]
            payload["thinking"] = ["type":"enabled"]
            payload["max_tokens"] = 8192
        }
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
                if ["search","deep_search"].contains(kind) || (dict["tool_search"] as? Int ?? 0) > 0 || (dict["tool_fetch"] as? Int ?? 0) > 0 ||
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

}
