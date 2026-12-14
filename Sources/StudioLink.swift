import SwiftUI
import ImageIO

enum StudioItem {
    static func image(_ url: URL, size: Int) -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: size
              ] as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }
    static func web(_ raw: String) -> URL? {
        guard raw.utf8.count <= 8192, let u = URL(string: raw), u.scheme == "https",
              let h = u.host?.lowercased(), h.contains("."), !h.hasSuffix(".local"),
              h.last?.isLetter == true, u.user == nil, u.password == nil,
              u.port == nil || u.port == 443 else { return nil }
        return u
    }
}
