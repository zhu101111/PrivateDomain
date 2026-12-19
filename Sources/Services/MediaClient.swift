import Foundation
import ImageIO
import UIKit

struct MediaFailure: LocalizedError {
    let errorDescription: String?
    let statusCode: Int?
    init(_ message: String, statusCode: Int? = nil) {
        errorDescription = message
        self.statusCode = statusCode
    }
}

enum MediaClient {
    enum Output: Equatable {
        case bytes(Data)
        case link(URL)
    }

    // Only the configured endpoint receives the template, headers and credentials.
    private final class RedirectPolicy: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForResource = 300
        return URLSession(configuration: config, delegate: RedirectPolicy(), delegateQueue: nil)
    }()

    static func request(_ endpoint: MediaEndpoint, input: String) throws -> URLRequest {
        try buildRequest(endpoint.requestEndpoint(), input: input)
    }

    private static func buildRequest(_ endpoint: MediaEndpoint, input: String) throws -> URLRequest {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw MediaFailure("请先填写要生成的内容。") }
        let values = ["text": text, "prompt": text, "input": text, "voice": endpoint.voice,
                      "model": endpoint.model, "size": endpoint.size]
        let address = endpoint.url.trimmingCharacters(in: .whitespacesAndNewlines)
        // Path components may contain a model or voice ID. Never substitute into the host.
        let base = address.replacingOccurrences(of: "{{voice}}", with: "voice")
            .replacingOccurrences(of: "{{model}}", with: "model")
        guard let baseURL = webURL(base), let origin = URLComponents(url: baseURL, resolvingAgainstBaseURL: false),
              let host = origin.host, !address.contains("{{key}}") else {
            throw MediaFailure("请填写完整的 HTTP 或 HTTPS 接口地址，密钥请放在请求头。")
        }
        let encoded = values.filter { $0.key == "voice" || $0.key == "model" }
            .mapValues { $0.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "" }
        guard let url = webURL(expand(address, with: encoded)), url.host == host,
              var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            throw MediaFailure("请检查接口地址。音色和模型变量只能用于路径或查询参数。")
        }

        guard ["{{text}}", "{{prompt}}", "{{input}}"].contains(where: { endpoint.parameters.contains($0) }),
              let parameters = try? JSONSerialization.jsonObject(with: Data(endpoint.parameters.utf8)) as? [String: Any] else {
            throw MediaFailure("请求参数必须是 JSON 对象，并含有 {{text}} 或 {{prompt}}。")
        }
        // Decode first so user input is escaped once and cannot change the JSON structure.
        func substitute(_ value: Any) -> Any {
            if let string = value as? String { return expand(string, with: values) }
            if let array = value as? [Any] { return array.map(substitute) }
            if let object = value as? [String: Any] { return object.mapValues(substitute) }
            return value
        }
        var fields = parameters.mapValues(substitute)
        // Do not change a legacy template unless the user explicitly selected a model.
        if endpoint.kind == .image && !endpoint.usesModel && !endpoint.activeModel.isEmpty {
            if endpoint.isWebUI {
                var overrides = fields["override_settings"] as? [String: Any] ?? [:]
                overrides["sd_model_checkpoint"] = endpoint.activeModel
                fields["override_settings"] = overrides
                fields["override_settings_restore_afterwards"] = true
            } else {
                fields["model"] = endpoint.activeModel
            }
        }
        var body: Data?
        if endpoint.method == .get || endpoint.method == .form {
            var items: [URLQueryItem] = []
            for key in fields.keys.sorted() {
                guard let field = fields[key] else { continue }
                let value: String
                if let string = field as? String { value = string }
                else {
                    let data = try JSONSerialization.data(withJSONObject: field, options: [.fragmentsAllowed])
                    value = String(decoding: data, as: UTF8.self)
                }
                items.append(URLQueryItem(name: key, value: value))
            }
            var encoded = URLComponents()
            encoded.queryItems = items
            let query = (encoded.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B")
            if endpoint.method == .form {
                body = Data(query.utf8)
            } else {
                parts.percentEncodedQuery = [parts.percentEncodedQuery, query].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "&")
            }
        } else {
            body = try JSONSerialization.data(withJSONObject: fields)
        }
        guard let finalURL = parts.url else { throw MediaFailure("请求地址无效。") }
        var request = URLRequest(url: finalURL, timeoutInterval: 180)
        request.httpMethod = endpoint.method == .form ? "POST" : endpoint.method.rawValue
        request.httpBody = body
        if body != nil {
            let type = endpoint.method == .form ? "application/x-www-form-urlencoded" : "application/json"
            request.setValue(type, forHTTPHeaderField: "Content-Type")
        }
        try addHeaders(endpoint, to: &request)
        if !endpoint.pollURL.isEmpty {
            _ = try pollRequest(endpoint, original: request, id: "sample")
        }
        return request
    }

    static func addHeaders(_ endpoint: MediaEndpoint, to request: inout URLRequest) throws {
        let headersText = endpoint.headers.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let headers = try? JSONDecoder().decode([String: String].self, from: Data((headersText.isEmpty ? "{}" : headersText).utf8)) else {
            throw MediaFailure("请求头请填写 JSON 对象，每一项的值都要加双引号。")
        }
        let key = endpoint.key.trimmingCharacters(in: .whitespacesAndNewlines)
        for (name, template) in headers {
            if key.isEmpty && template.contains("{{key}}") { continue }
            let value = expand(template, with: ["key": key])
            guard name.range(of: #"^[a-zA-Z0-9_-]+$"#, options: .regularExpression) != nil,
                  !["host", "content-length", "transfer-encoding", "connection"].contains(name.lowercased()),
                  value.rangeOfCharacter(from: .controlCharacters) == nil else {
                throw MediaFailure("请检查请求头名称，值中不能有换行符。")
            }
            request.setValue(value, forHTTPHeaderField: name)
        }
    }

    private static func expand(_ template: String, with fields: [String: String]) -> String {
        var result = ""
        var rest = template[...]
        while let start = rest.range(of: "{{"), let end = rest[start.upperBound...].range(of: "}}") {
            let name = String(rest[start.upperBound..<end.lowerBound])
            result += rest[..<start.lowerBound]
            result += fields[name] ?? String(rest[start.lowerBound..<end.upperBound])
            rest = rest[end.upperBound...]
        }
        return result + rest
    }

    static func webURL(_ raw: String) -> URL? {
        guard let url = URL(string: raw), let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme), let host = url.host, !host.isEmpty,
              url.user == nil, url.password == nil, url.fragment == nil else { return nil }
        return url
    }

    private static func field(_ path: String, in object: Any, allowNumber: Bool = false) -> String? {
        var item = object
        let tokens = path.split(whereSeparator: { ".[]".contains($0) })
        for token in tokens where token != "$" {
            if let values = item as? [String: Any], let next = values[String(token)] { item = next }
            else if let array = item as? [Any], let index = Int(token), array.indices.contains(index) { item = array[index] }
            else { return nil }
        }
        if allowNumber, let number = item as? NSNumber { return number.stringValue }
        return (item as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func unpack(_ data: Data, endpoint: MediaEndpoint) throws -> Output {
        guard !data.isEmpty else { throw MediaFailure("服务没有返回内容。") }
        if endpoint.kind == .image { try checkImageResponse(data, downloaded: false) }
        let path = endpoint.responsePath.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefixLength = data.starts(with: [0xef, 0xbb, 0xbf]) ? 3 : 0
        let first = data.dropFirst(prefixLength).first { ![9, 10, 13, 32].contains($0) }
        if path.isEmpty && first != 123 && first != 91 && first != 34 { return .bytes(data) }
        guard let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
            throw MediaFailure("返回内容不是 JSON。如果服务直接返回文件，请清空返回字段。")
        }
        if endpoint.kind == .image && path.isEmpty, let root = object as? [String: Any],
           let image = try geminiImage(in: root) { return .bytes(image) }
        let defaults = endpoint.kind == .speech
            ? ["audio", "audio_url", "data.audio", "data.audio_url", "data[0].url", "data", "url", "output", "$"]
            : ["data[0].b64_json", "data[0].url", "images[0].url", "images[0]", "image", "image_url", "url", "output[0]", "output", "$"]
        let paths = path.isEmpty ? defaults : [path]
        guard var raw = paths.lazy.compactMap({ field($0, in: object) }).first(where: { !$0.isEmpty }) else {
            if endpoint.kind == .image {
                if !path.isEmpty && defaults.contains(where: { field($0, in: object)?.isEmpty == false }) {
                    throw MediaFailure("指定的返回字段没有图片。请在「自定义请求与返回」中清空返回字段路径，改用自动识别。")
                }
                if let fields = object as? [String: Any] {
                    if fields["error"] != nil && !(fields["error"] is NSNull) {
                        throw MediaFailure("生图服务返回了错误。请检查模型、密钥分组和请求参数，并查看服务商的请求记录。")
                    }
                    if fields["task_id"] != nil || fields["taskId"] != nil ||
                        (fields["id"] != nil && fields["status"] != nil && fields["data"] == nil) {
                        throw MediaFailure("接口返回了任务信息。请先查看服务端任务记录，避免重复计费。异步接口需在「自定义请求与返回」中配置查询地址。")
                    }
                }
                throw MediaFailure("生图接口返回了 JSON，但没有找到图片。请检查模型和返回字段，例如 data[0].b64_json 或 data[0].url。")
            }
            throw MediaFailure("找不到媒体字段。请检查返回路径，异步任务 ID 不能直接播放或显示。")
        }
        if raw.prefix(4).lowercased() == "http", let url = webURL(raw) { return .link(url) }
        if raw.hasPrefix("data:"), let comma = raw.firstIndex(of: ",") {
            raw = String(raw[raw.index(after: comma)...])
        }
        let encoded = raw.replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\n", with: "")
        guard let decoded = Data(base64Encoded: encoded), !decoded.isEmpty else {
            throw MediaFailure("返回字段应为音频或图片的 Base64 数据或完整下载地址。")
        }
        return .bytes(decoded)
    }

    static func pollRequest(_ endpoint: MediaEndpoint, original: URLRequest, id: String) throws -> URLRequest {
        let token = id.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        guard let source = original.url, !token.isEmpty, !endpoint.taskIDPath.isEmpty,
              endpoint.pollURL.contains("{{id}}"),
              let url = webURL(endpoint.pollURL.replacingOccurrences(of: "{{id}}", with: token)),
              source.host?.lowercased() == url.host?.lowercased(),
              source.scheme?.lowercased() == url.scheme?.lowercased(), source.port == url.port else {
            throw MediaFailure("异步查询地址需与生成接口同源，且包含 {{id}}。")
        }
        var query = URLRequest(url: url, timeoutInterval: 30)
        query.allHTTPHeaderFields = original.allHTTPHeaderFields
        query.setValue(nil, forHTTPHeaderField: "Content-Type")
        return query
    }

    static func pollResult(_ data: Data, endpoint: MediaEndpoint) throws -> Output? {
        guard let object = try? JSONSerialization.jsonObject(with: data) else {
            return try unpack(data, endpoint: endpoint)
        }
        let state = field(endpoint.statusPath, in: object)?.lowercased() ?? ""
        if ["failed", "failure", "error", "canceled", "cancelled", "stopped", "expired"].contains(state) {
            throw MediaFailure("服务端的生成任务失败或已取消。")
        }
        if ["pending", "starting", "queued", "running", "processing", "in_progress", "submitted"].contains(state) {
            return nil
        }
        if ["completed", "succeeded", "success", "done", "finished"].contains(state) {
            return try unpack(data, endpoint: endpoint)
        }
        return try? unpack(data, endpoint: endpoint)
    }

    static func result(_ configured: MediaEndpoint, input: String,
                       fetch: (URLRequest) async throws -> Data,
                       wait: () async throws -> Void) async throws -> Output {
        let endpoint = try configured.requestEndpoint()
        let initial = try buildRequest(endpoint, input: input)
        try Task.checkCancellation()
        let data = try await mediaResponse(initial, service: configured, stage: .submit, fetch: fetch)
        if endpoint.pollURL.isEmpty { return try unpack(data, endpoint: endpoint) }
        guard let object = try? JSONSerialization.jsonObject(with: data),
              let id = field(endpoint.taskIDPath, in: object, allowNumber: true) else {
            throw MediaFailure("未找到任务编号，请检查任务 ID 字段。")
        }
        let query = try pollRequest(endpoint, original: initial, id: id)
        for _ in 0..<90 {
            try await wait()
            try Task.checkCancellation()
            let reply = try await mediaResponse(query, service: configured, stage: .poll, fetch: fetch)
            if let output = try pollResult(reply, endpoint: endpoint) { return output }
        }
        throw MediaFailure("等待生成结果超时。请先查看服务端任务记录，避免重复计费。")
    }

    static func generate(_ endpoint: MediaEndpoint, input: String,
                         fetch: (URLRequest) async throws -> Data = download) async throws -> Data {
        let output = try await result(endpoint, input: input, fetch: fetch, wait: {
            try await Task.sleep(nanoseconds: 2_000_000_000)
        })
        try Task.checkCancellation()
        let media: Data
        switch output {
        case .bytes(let bytes): media = bytes
        case .link(let url):
            guard !endpoint.url.lowercased().trimmingCharacters(in: .whitespaces).hasPrefix("https:") || url.scheme?.lowercased() == "https" else {
                throw MediaFailure("HTTPS 接口返回了未加密的下载地址。")
            }
            media = try await mediaResponse(URLRequest(url: url, timeoutInterval: 120),
                                            service: endpoint, stage: .download, fetch: fetch)
            if endpoint.kind == .image { try checkImageResponse(media, downloaded: true) }
        }
        try Task.checkCancellation()
        return endpoint.kind == .image ? try imageData(media) : media
    }

    static func download(_ request: URLRequest) async throws -> Data {
        let (file, response) = try await session.download(for: request)
        defer { try? FileManager.default.removeItem(at: file) }
        guard let http = response as? HTTPURLResponse else { throw MediaFailure("未收到 HTTP 响应。") }
        switch http.statusCode {
        case 200..<300: break
        case 300..<400: throw MediaFailure("接口要求重定向，请改填最终地址。")
        case 401, 403: throw MediaFailure("鉴权失败，请检查密钥、请求头和模型权限。", statusCode: http.statusCode)
        case 429: throw MediaFailure("请求过于频繁或额度不足，请稍后再试。", statusCode: http.statusCode)
        default: throw MediaFailure("服务返回 HTTP \(http.statusCode)，请检查地址、模型名和请求参数。", statusCode: http.statusCode)
        }
        let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size > 0, size <= 48 * 1024 * 1024 else { throw MediaFailure("返回文件为空或超过 48 MB。") }
        return try Data(contentsOf: file)
    }

    // Gateways sometimes return a successful HTTP status for the dashboard or a login page.
    // Diagnose the stage without displaying URLs, headers, prompts or raw server content.
    private static func checkImageResponse(_ data: Data, downloaded: Bool) throws {
        let prefix = String(decoding: data.prefix(512), as: UTF8.self)
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{feff}")))
            .lowercased()
        if prefix.hasPrefix("<!doctype html") || prefix.hasPrefix("<html") ||
            prefix.hasPrefix("<head") || prefix.hasPrefix("<body") ||
            (prefix.hasPrefix("<!--") && prefix.contains("<html")) {
            if downloaded {
                throw MediaFailure("图片下载链接打开的是网页。请检查链接是否过期、需要登录或被拦截。")
            }
            throw MediaFailure("生图接口返回了网页。请填写完整生图地址，不能只填域名或控制台地址。OpenAI 兼容接口通常以 /v1/images/generations 结尾。")
        }
        if downloaded && (prefix.hasPrefix("{") || prefix.hasPrefix("[") || prefix.hasPrefix("<")) {
            throw MediaFailure("图片下载链接返回了文档。请检查链接是否有效，且无需额外鉴权即可下载图片。")
        }
        if prefix.hasPrefix("event:") || (prefix.hasPrefix("data:") && !prefix.hasPrefix("data:image/")) {
            throw MediaFailure("接口返回了流式数据。请关闭请求中的 stream 选项，使用非流式生图。")
        }
    }

    // Keep the chat attachment and the character asset in the JPEG format used by the composer.
    static func imageData(_ bytes: Data) throws -> Data {
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                         kCGImageSourceCreateThumbnailWithTransform: true,
                                         kCGImageSourceThumbnailMaxPixelSize: 4096]
        guard let source = CGImageSourceCreateWithData(bytes as CFData, nil),
              let bitmap = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw MediaFailure("收到 \(bytes.count) 字节，但无法解码为图片。请检查返回字段、文件完整性和图片格式。")
        }
        let image = UIImage(cgImage: bitmap)
        for quality: CGFloat in [0.94, 0.82, 0.65] {
            if let jpeg = image.jpegData(compressionQuality: quality), jpeg.count <= 8 * 1024 * 1024 { return jpeg }
        }
        throw MediaFailure("图片过大，请调低生图尺寸后重试。")
    }
}
