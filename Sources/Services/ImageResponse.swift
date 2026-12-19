import Foundation

extension MediaClient {
    // Only decode actual inline images. A candidate may start with text or hidden thought parts.
    static func geminiImage(in root: [String: Any]) throws -> Data? {
        if let feedback = root["promptFeedback"] as? [String: Any],
           let reason = feedback["blockReason"] as? String, !reason.isEmpty {
            throw MediaFailure("Gemini 拦截了本次生图请求，请调整画面描述。")
        }
        guard let candidates = root["candidates"] as? [[String: Any]] else { return nil }
        var blocked = false
        var invalidData = false
        for candidate in candidates {
            let finish = candidate["finishReason"] as? String ?? ""
            if ["SAFETY", "IMAGE_SAFETY", "BLOCKLIST", "PROHIBITED_CONTENT", "IMAGE_PROHIBITED_CONTENT"].contains(finish) {
                blocked = true
                continue
            }
            guard let content = candidate["content"] as? [String: Any],
                  let parts = content["parts"] as? [[String: Any]] else { continue }
            for part in parts where part["thought"] as? Bool != true {
                guard let inline = (part["inlineData"] ?? part["inline_data"]) as? [String: Any],
                      let value = inline["data"] as? String else { continue }
                let type = (inline["mimeType"] ?? inline["mime_type"]) as? String
                if let type, !type.lowercased().hasPrefix("image/") { continue }
                let base64 = value.replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\n", with: "")
                if let bytes = Data(base64Encoded: base64), !bytes.isEmpty { return bytes }
                invalidData = true
            }
        }
        if blocked { throw MediaFailure("Gemini 未提供图片，回复被内容策略拦截。") }
        if invalidData { throw MediaFailure("Gemini 返回的图片数据不完整，无法解码。") }
        throw MediaFailure("Gemini 回复中没有图片。请确认模型支持生图，并在提示词里明确要求生成图片。")
    }

    enum ImageStage: String {
        case submit = "提交生图请求"
        case poll = "查询生图任务"
        case download = "下载生成图片"
    }

    static func mediaResponse(_ request: URLRequest, service: MediaEndpoint, stage: ImageStage,
                              fetch: (URLRequest) async throws -> Data) async throws -> Data {
        do {
            return try await fetch(request)
        } catch let failure as MediaFailure where service.kind == .image {
            let hint: String
            switch (stage, failure.statusCode) {
            case (.submit, 404) where !service.isGeminiImage && service.geminiImageURL != nil:
                hint = "HTTP 404。若密钥分组要求 Gemini 接口协议，请开启「Gemini 原生协议」后再试。"
            case (.submit, 404):
                hint = "HTTP 404。请核对服务地址、模型 ID 和密钥分组支持的协议。"
            case (.poll, 404):
                hint = "HTTP 404。请核对任务查询地址和任务编号，先查看服务端记录，避免重复计费。"
            case (.download, 404):
                hint = "HTTP 404。图片链接可能已过期。请先查看服务端生成记录，避免重复计费。"
            default:
                hint = failure.localizedDescription
            }
            throw MediaFailure("\(stage.rawValue)失败。\(hint)", statusCode: failure.statusCode)
        }
    }
}
