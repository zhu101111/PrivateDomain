import Foundation
import UIKit

struct StorageStats: Sendable {
    var workspaceBytes: Int64
    var mediaBytes: Int64
    var mediaFileCount: Int

    var totalBytes: Int64 { workspaceBytes + mediaBytes }

    var formattedTotal: String {
        ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file)
    }

    var formattedMedia: String {
        ByteCountFormatter.string(fromByteCount: mediaBytes, countStyle: .file)
    }
}

final class StorageService: @unchecked Sendable {
    static let shared = StorageService()

    private let fileManager = FileManager.default
    let rootDirectory: URL
    let mediaDirectory: URL
    let workspaceFileURL: URL

    init(customRoot: URL? = nil) {
        if let customRoot = customRoot {
            self.rootDirectory = customRoot
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
            self.rootDirectory = appSupport.appendingPathComponent("PrivateDomain", isDirectory: true)
        }
        self.mediaDirectory = rootDirectory.appendingPathComponent("Media", isDirectory: true)
        self.workspaceFileURL = rootDirectory.appendingPathComponent("workspace.json", isDirectory: false)
        ensureDirectories()
    }

    func ensureDirectories() {
        try? fileManager.createDirectory(at: rootDirectory, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: mediaDirectory, withIntermediateDirectories: true)
    }

    func loadWorkspace() -> TavernWorkspaceData? {
        guard fileManager.fileExists(atPath: workspaceFileURL.path),
              let data = try? Data(contentsOf: workspaceFileURL) else {
            return nil
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode(TavernWorkspaceData.self, from: data) {
            return decoded
        }
        return try? JSONDecoder().decode(TavernWorkspaceData.self, from: data)
    }

    func saveWorkspace(_ workspace: TavernWorkspaceData) throws {
        ensureDirectories()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted]
        let data = try encoder.encode(workspace)
        try data.write(to: workspaceFileURL, options: [.atomic])
    }

    @discardableResult
    func saveMedia(_ data: Data, preferredExtension: String = "png") -> String? {
        ensureDirectories()
        let cleanExt = preferredExtension.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let ext = cleanExt.isEmpty ? "png" : cleanExt
        let fileName = "\(UUID().uuidString).\(ext)"
        let targetURL = mediaDirectory.appendingPathComponent(fileName)
        do {
            try data.write(to: targetURL, options: [.atomic])
            return fileName
        } catch {
            return nil
        }
    }

    @discardableResult
    func saveNamedMedia(_ data: Data, fileName: String) -> String? {
        ensureDirectories()
        let safeName = (fileName as NSString).lastPathComponent
        let targetURL = mediaDirectory.appendingPathComponent(safeName)
        do {
            try data.write(to: targetURL, options: [.atomic])
            return safeName
        } catch {
            return nil
        }
    }

    func mediaURL(for fileName: String?) -> URL? {
        guard let name = fileName, !name.isEmpty else { return nil }
        let url = mediaDirectory.appendingPathComponent(name)
        return fileManager.fileExists(atPath: url.path) ? url : nil
    }

    func loadMediaData(fileName: String?) -> Data? {
        guard let url = mediaURL(for: fileName) else { return nil }
        return try? Data(contentsOf: url)
    }

    func loadCompressedJPEGBase64(fileName: String) -> String? {
        guard let data = loadMediaData(fileName: fileName) else { return nil }
        if let img = UIImage(data: data), let jpeg = img.jpegData(compressionQuality: 0.8) {
            return jpeg.base64EncodedString()
        }
        return data.base64EncodedString()
    }

    func computeStats() -> StorageStats {
        let wsSize = (try? fileManager.attributesOfItem(atPath: workspaceFileURL.path)[.size] as? Int64) ?? 0
        var mediaTotal: Int64 = 0
        var count = 0
        if let files = try? fileManager.contentsOfDirectory(at: mediaDirectory, includingPropertiesForKeys: [.fileSizeKey]) {
            for url in files {
                if let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) {
                    mediaTotal += Int64(size)
                    count += 1
                }
            }
        }
        return StorageStats(workspaceBytes: wsSize, mediaBytes: mediaTotal, mediaFileCount: count)
    }

    func cleanupOrphanMedia(referencedFileNames: Set<String>) -> Int {
        guard let files = try? fileManager.contentsOfDirectory(at: mediaDirectory, includingPropertiesForKeys: nil) else {
            return 0
        }
        var removed = 0
        for url in files {
            if !referencedFileNames.contains(url.lastPathComponent) {
                try? fileManager.removeItem(at: url)
                removed += 1
            }
        }
        return removed
    }

    func exportBackupData(workspace: TavernWorkspaceData, includeAPIKeys: Bool) throws -> Data {
        var sanitized = workspace
        if !includeAPIKeys {
            sanitized.apiConnections = sanitized.apiConnections.map { conn in
                var copy = conn
                copy.apiKey = ""
                return copy
            }
        }

        // Embed referenced media files as Base64 for self-contained portable backup
        let referenced = collectReferencedMedia(in: sanitized)
        var mediaMap: [String: String] = [:]
        for name in referenced {
            if let data = loadMediaData(fileName: name), data.count <= 8 * 1024 * 1024 {
                mediaMap[name] = data.base64EncodedString()
            }
        }

        let appVer = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let bundle = TavernBackupBundle(
            appVersion: appVer,
            includesAPIKeys: includeAPIKeys,
            workspace: sanitized,
            embeddedMediaBase64: mediaMap
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted]
        return try encoder.encode(bundle)
    }

    func restoreMedia(from bundle: TavernBackupBundle) {
        for (fileName, b64) in bundle.embeddedMediaBase64 {
            if let data = Data(base64Encoded: b64) {
                saveNamedMedia(data, fileName: fileName)
            }
        }
    }

    func collectReferencedMedia(in workspace: TavernWorkspaceData) -> Set<String> {
        var set = Set<String>()
        for card in workspace.characters {
            if let a = card.avatarFileName { set.insert(a) }
            for asset in card.assets where !asset.localFileName.isEmpty {
                set.insert(asset.localFileName)
            }
        }
        for persona in workspace.personas {
            if let a = persona.avatarFileName { set.insert(a) }
        }
        for theme in workspace.themes {
            if let bg = theme.backgroundImageFileName { set.insert(bg) }
        }
        for session in workspace.sessions {
            for msg in session.messages {
                for img in msg.imageFileNames { set.insert(img) }
            }
        }
        return set
    }

    func writeTemporaryExportFile(data: Data, fileName: String) throws -> URL {
        let tempDir = fileManager.temporaryDirectory.appendingPathComponent("PrivateDomainExports", isDirectory: true)
        try? fileManager.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let safeName = fileName.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: ":", with: "_")
        let url = tempDir.appendingPathComponent(safeName)
        try data.write(to: url, options: [.atomic])
        return url
    }
}
