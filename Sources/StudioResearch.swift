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

    static func messages(_ prompt: String, mode: StudioMode, instructions: String,
                         after turns: [SearchTurn]) -> [[String: String]] {
        var result: [[String: String]] = []
        var system = instructions.trimmingCharacters(in: .whitespacesAndNewlines)
        if mode == .card {
            system = """
            你是角色卡创作助手。结合本次对话迭代同一张卡，不确定作品或版本时先询问。
            联网核对原作资料，标明存在争议和原创补充的内容。没有来源时不要声称查证过。
            讨论时自然回答。需要生成或修改角色卡时，给出更新后的完整版本。除非另有格式要求，
            请按“姓名：、设定：、性格：、情景：、开场白：、对话示例：、标签：、备注：”分行写，标签用逗号分隔。
            """ + (system.isEmpty ? "" : "\n\n" + system)
        }
        let context = [system, DeviceTimeContext.prompt()].filter { !$0.isEmpty }.joined(separator: "\n\n")
        result.append(["role": "system", "content": context])
        // Store full replies locally. Only send bounded, completed pairs from this conversation.
        let limit = mode == .card ? 6000 : 2500
        for turn in turns.lazy.filter({ $0.complete }).suffix(mode.contextLimit) {
            result.append(["role": "user", "content": String(turn.question.prefix(mode == .card ? 2000 : 1000))])
            result.append(["role": "assistant", "content": String(turn.answer.prefix(limit))])
        }
        let prefix = mode == .search ? "请联网搜索，直接回答。\n" : ""
        result.append(["role": "user", "content": prefix + prompt])
        return result
    }

    static func request(_ conn: APIConnection, model: String, prompt: String, deepSeekTools: Bool? = nil,
                        mode: StudioMode = .search, instructions: String = "", after turns: [SearchTurn] = []) throws -> URLRequest {
        let useResponses = conn.inferredOpenAIProtocol == .responses
        let url = try useResponses ? conn.responsesURL() : conn.chatURL()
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
        let dialogue = messages(prompt, mode: mode, instructions: instructions, after: turns)
        var payload: [String:Any]
        if useResponses {
            let input: [[String: Any]] = dialogue.map { row in
                [
                    "role": row["role"] ?? "user",
                    "content": [["type": "input_text", "text": row["content"] ?? ""]]
                ]
            }
            payload = ["model": resolved, "stream": false, "input": input]
            if tools {
                payload["reasoning"] = ["effort": "medium"]
                payload["max_output_tokens"] = 8192
            }
        } else {
            payload = ["model":resolved, "stream":tools, "messages": dialogue]
        }
        if tools && !useResponses {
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
              let parsed = LLMClient.parseSingleJSONResponse(data, provider: .openAICompatible),
              !parsed.contentDelta.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw Failure.format }
        let content = parsed.contentDelta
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
        // Search citations and tool metadata across both Chat Completions and Responses envelopes.
        // The latter stores them under output items instead of choices[0].message.
        scan(root, depth: 0)
        return (content, draft, excerpts)
    }

}
