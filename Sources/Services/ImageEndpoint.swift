import Foundation

extension MediaEndpoint {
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
