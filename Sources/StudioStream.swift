import Foundation

struct StudioStream {
    typealias Object = [String:Any]
    var content = ""
    var meta: Object = [:]
    var usage: Object = [:]
    var calls: [Object] = []
    var complete = false
    var lastUpdate = Date.distantPast
    var lastPhase = ""
    mutating func accept(_ chunk: Object) throws -> String? {
        if chunk["error"] != nil && !(chunk["error"] is NSNull) { throw StudioResearch.Failure.format }
        if let u = chunk["usage"] as? Object { usage = u }
        if chunk["type"] as? String == "response.completed", let response = chunk["response"] as? Object {
            if content.isEmpty { content = LLMClient.parseGenericOpenAI(response)?.contentDelta ?? "" }
            meta["response"] = response
            complete = true
            return nil
        }
        let choice = (chunk["choices"] as? [Object])?.first ?? [:]
        let d = choice["delta"] as? Object ?? choice["message"] as? Object ?? [:]
        for key in ["server_tool_calls","annotations","citations","search_results"] {
            if let list = (d[key] ?? choice[key]) as? [Object], !list.isEmpty { meta[key] = (meta[key] as? [Object] ?? []) + list }
        }
        if let reason = choice["finish_reason"] as? String {
            guard reason == "stop" || reason == "length" else { throw StudioResearch.Failure.format }
            complete = true
        }
        let eventType = (chunk["type"] as? String ?? "").lowercased()
        let parsed = eventType.hasSuffix(".done") || eventType.hasSuffix(".completed")
            ? nil
            : LLMClient.parseGenericOpenAI(chunk)
        let piece = parsed?.contentDelta ?? ""
        content += piece
        if let e = choice["server_tool_event"] as? Object, let call = e["call"] as? Object {
            let action = call["action"] as? Object ?? [:]
            let terms = (action["queries"] as? [String])?.joined(separator: "、") ?? ""
            if e["type"] as? String == "call_started" {
                if !terms.isEmpty { return "正在搜「\(terms.prefix(140))」" }
                if let raw = action["url"] as? String, let host = URL(string: raw)?.host { return "正在查阅 \(host)" }
                return (call["kind"] as? String ?? "").contains("image") ? "正在以图搜图" : "已发起联网查询"
            }
            if e["type"] as? String == "call_completed" {
                if call["status"] as? String == "failed" { return "此次查询失败，等待模型反馈" }
                calls.append(call)
                if let pages = call["sources"] as? [Object] {
                    let hosts = pages.prefix(3).compactMap { ($0["url"] as? String).flatMap { URL(string: $0)?.host } }
                    return "返回 \(pages.count) 条结果 · " + hosts.joined(separator: "、")
                }
                return "网页查阅完成"
            }
        }
        let reasoning = parsed?.reasoningDelta ?? ""
        let phase = !piece.isEmpty ? "正在整理回复" : (!reasoning.isEmpty ? "模型正在分析" : "")
        guard !phase.isEmpty, phase != lastPhase || Date().timeIntervalSince(lastUpdate) >= 2 else { return nil }
        lastPhase = phase; lastUpdate = Date()
        return piece.isEmpty ? phase : "\(phase) · 已收到 \(content.count) 字"
    }
    func finish() throws -> Data {
        guard complete else { throw StudioResearch.Failure.format }
        var message = meta
        message["content"] = content
        if message["server_tool_calls"] == nil && !calls.isEmpty { message["server_tool_calls"] = [["calls":calls]] }
        return try JSONSerialization.data(withJSONObject: ["choices":[["message":message]], "usage":usage])
    }
    static func read(_ request: URLRequest, partial: (@MainActor (String) -> Void)? = nil, event: @escaping @MainActor (String) -> Void) async throws -> Data {
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(code) else { throw StudioResearch.Failure.http(code) }
        var stream = StudioStream()
        var json = ""
        var sse = false
        var lastPreview = Date.distantPast
        for try await line in bytes.lines {
            try Task.checkCancellation()
            if !sse && json.isEmpty {
                if line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
                try LLMClient.checkFirstLine(line)
            }
            guard line.hasPrefix("data:") else {
                if !sse && !line.hasPrefix(":") { json += line + "\n" }
                continue
            }
            sse = true
            let raw = line.dropFirst(5).trimmingCharacters(in: .whitespacesAndNewlines)
            if raw == "[DONE]" { stream.complete = true; break }
            guard !raw.isEmpty else { continue }
            if let chunk = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? Object {
                let before = stream.content.utf8.count
                if let update = try stream.accept(chunk) { await event(update) }
                if let partial, stream.content.utf8.count > before, Date().timeIntervalSince(lastPreview) > 0.18 {
                    lastPreview = Date()
                    await partial(stream.content)
                }
            } else if let delta = LLMClient.parseSSEPayload(raw, provider: .openAICompatible) {
                stream.content += delta.contentDelta
            }
        }
        if !sse && !json.isEmpty { return Data(json.utf8) }
        return try stream.finish()
    }
}
