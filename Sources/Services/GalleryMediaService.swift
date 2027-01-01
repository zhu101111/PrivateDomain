import CryptoKit
import Foundation
import ImageIO
import UIKit
import UniformTypeIdentifiers

struct GalleryMetadata: Sendable {
    let hash: String
    let width: Int
    let height: Int
    let bytes: Int64
    let ext: String
    let hasEmbeddedCard: Bool
    let embeddedCardName: String?

    func apply(to photo: inout GalleryPhoto) {
        photo.hasEmbeddedCard = hasEmbeddedCard
        photo.embeddedCardName = embeddedCardName
        photo.needsEmbeddedScan = nil
        photo.contentHash = hash
        photo.pixelWidth = width
        photo.pixelHeight = height
        photo.fileSizeBytes = bytes
    }
}

// Serialize expensive imports. A batch holds only file URLs, never an array of original images.
actor GalleryMediaService {
    static let shared = GalleryMediaService()

    static func fileExtension(_ data: Data) -> String {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(source) else { return "jpg" }
        return UTType(type as String)?.preferredFilenameExtension ?? "jpg"
    }

    static func inspect(_ data: Data) throws -> GalleryMetadata {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, options),
              let type = CGImageSourceGetType(source), let uti = UTType(type as String), uti.conforms(to: .image),
              let ext = uti.preferredFilenameExtension, StorageService.isMediaName(ext),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, options) as? [CFString: Any],
              let w = info[kCGImagePropertyPixelWidth] as? Int, let h = info[kCGImagePropertyPixelHeight] as? Int,
              min(w, h) > 0 else { throw MediaFailure("无法识别这张图片。") }
        let rotated = (info[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
        var name: String?
        let embedded = PNGChunkCodec.hasCharacterKeyword(data)
        if embedded, let payload = try? PNGChunkCodec.extractCharacterJSON(from: data),
           let json = try? JSONSerialization.jsonObject(with: payload.jsonData) as? [String: Any] {
            name = (json["data"] as? [String: Any])?["name"] as? String ?? json["name"] as? String
        }
        return GalleryMetadata(hash: SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined(),
                               width: rotated ? h : w, height: rotated ? w : h, bytes: Int64(data.count), ext: ext,
                               hasEmbeddedCard: embedded, embeddedCardName: name)
    }

    func readCard(at url: URL) throws -> ParsedCharacterImport {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        guard PNGChunkCodec.isPNG(data),
              case .character(let card) = try TavernFormatParser.parseFile(data: data, fileName: url.lastPathComponent)
        else { throw MediaFailure("这张图没有可用的角色卡。") }
        return card
    }

    func animation(at url: URL) -> GalleryAnimation? { GalleryAnimation(url) }

    func metadata(at url: URL) -> GalleryMetadata? {
        autoreleasepool { try? Self.inspect(Data(contentsOf: url, options: .mappedIfSafe)) }
    }

    func stage(_ data: Data) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try data.write(to: url, options: .atomic)
        return url
    }

    func stage(_ image: UIImage) throws -> URL {
        guard let data = image.pngData() else { throw MediaFailure("剪贴板图片无法读取。") }
        return try stage(data)
    }

    func save(_ url: URL, compact: Bool, excluding: Set<String>, storage: StorageService) throws -> GalleryPhoto? {
        try autoreleasepool {
            let bytes = try Data(contentsOf: url, options: .mappedIfSafe)
            return try save(bytes, compact: compact, excluding: excluding, storage: storage)
        }
    }

    func save(_ data: Data, compact: Bool, excluding: Set<String>, storage: StorageService) throws -> GalleryPhoto? {
        try autoreleasepool {
            var metadata = try Self.inspect(data)
            guard !excluding.contains(metadata.hash) else { return nil }
            let transcode = compact && !metadata.hasEmbeddedCard
            guard let image = GalleryImageLoader.thumbnail(data, pixels: transcode ? 4096 : 64) else {
                throw MediaFailure("无法读取图片内容。")
            }
            var bytes = data
            if transcode {
                guard let jpeg = image.jpegData(compressionQuality: 0.91) else { throw MediaFailure("无法转换为 JPEG。") }
                bytes = jpeg
                metadata = try Self.inspect(bytes)
                guard !excluding.contains(metadata.hash) else { return nil }
            }
            guard let name = storage.saveMedia(bytes, preferredExtension: metadata.ext) else {
                throw MediaFailure("写入失败，请检查存储空间。")
            }
            var photo = GalleryPhoto(fileName: name)
            metadata.apply(to: &photo)
            return photo
        }
    }

    func attachment(at url: URL) throws -> Data {
        try autoreleasepool { try MediaClient.imageData(Data(contentsOf: url, options: .mappedIfSafe)) }
    }
}

actor GalleryImageLoader {
    static let shared = GalleryImageLoader()

    static func thumbnail(_ data: Data, pixels: Int) -> UIImage? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, options) else { return nil }
        return thumbnail(source, pixels: pixels)
    }

    fileprivate static func thumbnail(_ source: CGImageSource, pixels: Int, index: Int = 0) -> UIImage? {
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, pixels)
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, index, opts as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }

    func image(at url: URL, pixels: Int, cached: Bool = false) -> UIImage? {
        guard !Task.isCancelled else { return nil }
        let key = "\(url.path)#\(pixels)"
        if cached, let existing = AvatarImageCache.shared.image(forKey: key) { return existing }
        return autoreleasepool {
            let options = [kCGImageSourceShouldCache: false] as CFDictionary
            guard let source = CGImageSourceCreateWithURL(url as CFURL, options),
                  let image = Self.thumbnail(source, pixels: pixels) else { return nil }
            if cached { AvatarImageCache.shared.setImage(image, forKey: key) }
            return image
        }
    }
}

// Decode only the next frame of a visible animation. Do not cache the frame array.
actor GalleryAnimation {
    private let source: CGImageSource
    private let count: Int
    private var index = 0

    init?(_ url: URL) {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) > 1 else { return nil }
        self.source = source
        count = CGImageSourceGetCount(source)
    }

    func next() -> (UIImage, UInt64)? {
        autoreleasepool {
            guard !Task.isCancelled, let image = GalleryImageLoader.thumbnail(source, pixels: 2048, index: index) else { return nil }
            let info = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [String: Any]
            let properties = (info?["{GIF}"] ?? info?["{WebP}"]) as? [String: Any]
            let delay = (properties?["UnclampedDelayTime"] ?? properties?["DelayTime"]) as? Double ?? 0.1
            index = (index + 1) % count
            return (image, UInt64(min(60, max(0.033, delay)) * 1_000_000_000))
        }
    }
}
