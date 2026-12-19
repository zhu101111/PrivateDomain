import Foundation

extension MediaEndpoint {
    var isGeminiImage: Bool { kind == .image && useGeminiImage }

    // Keep the original endpoint, template and model list intact when switching protocols.
    var geminiImageURL: URL? {
        let address = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard kind == .image, method == .post, !address.contains("{{"),
              let source = suggestedImageURL ?? MediaClient.webURL(address),
              var parts = URLComponents(url: source, resolvingAgainstBaseURL: false) else { return nil }
        var modelID = activeModel
        if modelID.hasPrefix("models/") || modelID.hasPrefix("google/") {
            modelID = String(modelID.dropFirst(7))
        }
        guard modelID.lowercased().hasPrefix("gemini-"),
              modelID.range(of: #"^[A-Za-z0-9._-]+$"#, options: .regularExpression) != nil else { return nil }
        var path = parts.percentEncodedPath
        while path.hasSuffix("/") { path.removeLast() }
        let endings = ["/v1/images/generations", "/v1beta/models", "/v1beta", "/images/generations"]
        guard let ending = endings.first(where: { path.lowercased().hasSuffix($0) }) else { return nil }
        path.removeLast(ending.count)
        parts.percentEncodedPath = path + "/v1beta/models/" + modelID + ":generateContent"
        return parts.url
    }

    func requestEndpoint() throws -> MediaEndpoint {
        guard isGeminiImage else { return self }
        guard let target = geminiImageURL else {
            throw MediaFailure("请选择 Gemini 生图模型，或关闭「Gemini 原生协议」后使用原接口。")
        }
        var copy = self
        copy.url = target.absoluteString
        copy.useGeminiImage = false
        copy.explicitImageModel = false
        copy.responsePath = ""
        copy.pollURL = ""
        copy.parameters = """
        {
          "contents": [{"role": "user", "parts": [{"text": "{{prompt}}"}]}],
          "generationConfig": {"responseModalities": ["TEXT", "IMAGE"]}
        }
        """
        return copy
    }

    // Offer an edit, never silently change where an existing custom service sends a prompt.
    var suggestedImageURL: URL? {
        let address = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard kind == .image, method == .post, !address.contains("{{"),
              let source = MediaClient.webURL(address),
              var parts = URLComponents(url: source, resolvingAgainstBaseURL: false) else { return nil }
        var path = parts.percentEncodedPath
        while path.hasSuffix("/") { path.removeLast() }
        switch path.lowercased() {
        case "", "/dashboard", "/models":
            if !path.isEmpty { parts.percentEncodedQuery = nil }
            path = "/v1"
        default:
            if path.lowercased().hasSuffix("/v1/models") {
                path.removeLast("/models".count)
            }
            guard path.lowercased().hasSuffix("/v1") else { return nil }
        }
        parts.percentEncodedPath = path + "/images/generations"
        return parts.url
    }
}
