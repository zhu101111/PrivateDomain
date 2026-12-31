import Foundation

extension Data {
    var documentPrefix: String {
        String(decoding: prefix(512), as: UTF8.self)
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{feff}")))
            .lowercased()
    }
}

extension String {
    /// Match the start of an HTTP document, never HTML inside a JSON reply.
    var isHTMLDocument: Bool {
        hasPrefix("<!doctype html") || hasPrefix("<html") ||
            hasPrefix("<head") || hasPrefix("<body") ||
            (hasPrefix("<!--") && contains("<html"))
    }
}
