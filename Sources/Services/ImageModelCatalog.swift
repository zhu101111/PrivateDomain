import Foundation

struct ImageModelOption: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let likelyImage: Bool

    static func parse(_ data: Data, webUI: Bool) throws -> [ImageModelOption] {
        guard let root = try? JSONSerialization.jsonObject(with: data) else {
            throw MediaFailure("模型列表没有返回 JSON，请检查列表地址或手动填写模型 ID。")
        }
        func records(_ value: Any) -> [Any]? {
            if let array = value as? [Any] { return array }
            guard let object = value as? [String: Any] else { return nil }
            for key in ["data", "models", "items", "results", "result"] {
                if let nested = object[key], let array = records(nested) { return array }
            }
            return nil
        }
        guard let list = records(root) else {
            throw MediaFailure("无法识别模型列表格式，请检查列表地址或手动填写模型 ID。")
        }
        var found: [String: Bool] = [:]
        for item in list {
            let fields = item as? [String: Any] ?? [:]
            let keys = webUI ? ["title", "model_name", "id", "name"] : ["id", "model", "model_name", "name", "title"]
            let raw = (item as? String) ?? keys.lazy.compactMap { fields[$0] as? String }.first ?? ""
            let id = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty else { continue }
            let architecture = fields["architecture"] as? [String: Any]
            let outputs = (architecture?["output_modalities"] as? [String]) ?? (fields["output_modalities"] as? [String]) ?? []
            let types = ["type", "sub_type", "modality", "task", "pipeline_tag"].compactMap { fields[$0] as? String }
            let description = ([id] + types + outputs).joined(separator: " ").lowercased()
            let hints = ["image", "dall-e", "dalle", "gpt-img", "flux", "kolors", "stable-diffusion",
                         "sdxl", "sd3", "seedream", "imagen", "text2img", "txt2img", "绘图", "生图"]
            let likely = webUI || hints.contains(where: { description.contains($0) })
            found[id] = likely || found[id] == true
        }
        guard !found.isEmpty else { throw MediaFailure("服务器没有返回可用模型。可刷新或手动填写模型 ID。") }
        return found.map { ImageModelOption(id: $0.key, likelyImage: $0.value) }
            .sorted { $0.id.localizedStandardCompare($1.id) == .orderedAscending }
    }
}

extension MediaClient {
    static func imageModelsRequest(_ endpoint: MediaEndpoint) throws -> URLRequest {
        let address = endpoint.url.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "{{model}}", with: "model")
        guard endpoint.kind == .image, let source = webURL(address),
              var parts = URLComponents(url: source, resolvingAgainstBaseURL: false) else {
            throw MediaFailure("请先填好完整的生图接口地址。也可以直接输入模型 ID。")
        }
        let custom = endpoint.modelListURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let target: URL
        if !custom.isEmpty {
            guard let url = webURL(custom), source.host?.lowercased() == url.host?.lowercased(),
                  source.scheme?.lowercased() == url.scheme?.lowercased(), source.port == url.port else {
                throw MediaFailure("为保护密钥，模型列表地址须与生图接口使用相同协议、域名和端口。")
            }
            target = url
        } else {
            // Keep reverse-proxy prefixes. Never copy generation query parameters into a catalog request.
            parts.percentEncodedQuery = nil
            var path = parts.percentEncodedPath
            while path.hasSuffix("/") { path.removeLast() }
            if endpoint.isWebUI, let slash = path.lastIndex(of: "/") {
                path = String(path.prefix(through: slash)) + "sd-models"
            } else if path.lowercased().hasSuffix("/images/generations") {
                path.removeLast("/images/generations".count)
                path += "/models"
            } else if !path.lowercased().hasSuffix("/models") {
                let segments = path.split(separator: "/")
                if let index = segments.lastIndex(where: { $0.range(of: #"^v[0-9]+(?:beta[0-9]*)?$"#, options: .regularExpression) != nil }) {
                    path = "/" + segments[...index].joined(separator: "/") + "/models"
                } else if segments.count > 1 {
                    path = "/" + segments.dropLast().joined(separator: "/") + "/models"
                } else {
                    path = "/v1/models"
                }
            }
            parts.percentEncodedPath = path
            guard let url = parts.url else { throw MediaFailure("无法推导模型列表地址，请手动指定。") }
            target = url
        }
        var request = URLRequest(url: target, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        try addHeaders(endpoint, to: &request)
        return request
    }

    static func fetchImageModels(_ endpoint: MediaEndpoint,
                                 fetch: (URLRequest) async throws -> Data = download) async throws -> [ImageModelOption] {
        let request = try imageModelsRequest(endpoint)
        try Task.checkCancellation()
        let data = try await fetch(request)
        try Task.checkCancellation()
        return try ImageModelOption.parse(data, webUI: endpoint.isWebUI)
    }
}
