import Foundation
import UIKit

enum DedicatedSubfolder: String, CaseIterable, Sendable {
    case characters = "角色卡"
    case lorebooks = "世界书"
    case presets = "预设"
    case regexScripts = "正则"
    case chatLogs = "聊天记录"
    case themes = "主题"
    case backups = "备份"
    case media = "媒体资源"

    var hintDescription: String {
        switch self {
        case .characters: return "放入 .png / .json / .charx / .zip 角色卡"
        case .lorebooks: return "放入世界书 .json 文件"
        case .presets: return "放入预设 .json 文件"
        case .regexScripts: return "放入正则脚本 .json 文件"
        case .chatLogs: return "放入 .jsonl / .json 聊天记录"
        case .themes: return "放入 .thm / .json 主题文件"
        case .backups: return "导出的完整备份会自动保存于此"
        case .media: return "头像、背景图与聊天图片附件"
        }
    }

    var isImportableDropFolder: Bool {
        switch self {
        case .characters, .lorebooks, .presets, .regexScripts, .chatLogs, .themes:
            return true
        case .backups, .media:
            return false
        }
    }
}

struct FolderFileCandidate: Sendable {
    let folder: DedicatedSubfolder
    let url: URL
    let fileName: String
    let fingerprint: String
}

struct StorageStats: Sendable {
    var workspaceBytes: Int64
    var mediaBytes: Int64
    var mediaFileCount: Int
    var dropFolderFileCount: Int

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
    /// Directly backed by iOS `Documents/` so the system Files app exposes "我的 iPhone › 私人邻域".
    let rootDirectory: URL
    let dataDirectory: URL
    let mediaDirectory: URL
    let workspaceFileURL: URL

    init(customRoot: URL? = nil) {
        if let customRoot = customRoot {
            self.rootDirectory = customRoot
        } else {
            let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
            self.rootDirectory = docs
        }
        self.dataDirectory = rootDirectory.appendingPathComponent("Data", isDirectory: true)
        self.mediaDirectory = rootDirectory.appendingPathComponent(DedicatedSubfolder.media.rawValue, isDirectory: true)
        self.workspaceFileURL = dataDirectory.appendingPathComponent("workspace.json", isDirectory: false)
        ensureDedicatedFolderStructure()
        if customRoot == nil {
            migrateLegacyApplicationSupportIfNeeded()
        }
    }

    func subfolderURL(_ folder: DedicatedSubfolder) -> URL {
        rootDirectory.appendingPathComponent(folder.rawValue, isDirectory: true)
    }

    /// Creates the visible folder hierarchy inside "我的 iPhone › 私人邻域" and drops a small readme so iOS Files immediately displays the app folder.
    func ensureDedicatedFolderStructure() {
        try? fileManager.createDirectory(at: rootDirectory, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: dataDirectory, withIntermediateDirectories: true)
        for sub in DedicatedSubfolder.allCases {
            try? fileManager.createDirectory(at: subfolderURL(sub), withIntermediateDirectories: true)
        }

        let readmeURL = rootDirectory.appendingPathComponent("专属文件夹说明.txt", isDirectory: false)
        if !fileManager.fileExists(atPath: readmeURL.path) {
            let guide = """
            【私人邻域 · 专属文件夹使用说明】

            你可以直接在苹果「文件」App 的「我的 iPhone › 私人邻域」中管理所有酒馆资料：

            • 角色卡/   —— 放入 .png / .json / .charx / .zip 角色卡文件
            • 世界书/   —— 放入 SillyTavern 世界书 .json 文件
            • 预设/     —— 放入聊天预设 .json 文件
            • 正则/     —— 放入正则脚本 .json 文件
            • 聊天记录/ —— 放入 .jsonl / .json 聊天存档
            • 主题/     —— 放入 .thm / .json 主题样式包
            • 备份/     —— 应用内创建的完整备份会自动保存到这里
            • 媒体资源/ —— 角色头像、聊天背景与发送的图片缓存

            把文件拖入对应子文件夹后，打开「私人邻域」点击「扫描专属文件夹」即可一键批量导入（自动去重）。
            """
            try? Data(guide.utf8).write(to: readmeURL, options: [.atomic])
        }
    }

    /// Migrates v1.0/v1.1 data from Application Support/PrivateDomain to Documents/ seamlessly.
    private func migrateLegacyApplicationSupportIfNeeded() {
        guard !fileManager.fileExists(atPath: workspaceFileURL.path) else { return }
        guard let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return }
        let legacyRoot = appSupport.appendingPathComponent("PrivateDomain", isDirectory: true)
        let legacyWorkspace = legacyRoot.appendingPathComponent("workspace.json", isDirectory: false)
        let legacyMedia = legacyRoot.appendingPathComponent("Media", isDirectory: true)

        if fileManager.fileExists(atPath: legacyWorkspace.path) {
            try? fileManager.copyItem(at: legacyWorkspace, to: workspaceFileURL)
        }
        if let files = try? fileManager.contentsOfDirectory(at: legacyMedia, includingPropertiesForKeys: nil) {
            for src in files {
                let dst = mediaDirectory.appendingPathComponent(src.lastPathComponent)
                if !fileManager.fileExists(atPath: dst.path) {
                    try? fileManager.copyItem(at: src, to: dst)
                }
            }
        }
    }

    /// Scans all user drop subfolders inside "我的 iPhone › 私人邻域" for importable files.
    func listDropFolderCandidates() -> [FolderFileCandidate] {
        ensureDedicatedFolderStructure()
        var results: [FolderFileCandidate] = []
        let ignoredNames: Set<String> = [".ds_store", "thumbs.db", "专属文件夹说明.txt"]

        for sub in DedicatedSubfolder.allCases where sub.isImportableDropFolder {
            let dir = subfolderURL(sub)
            guard let items = try? fileManager.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey],
                options: [.skipsHiddenFiles]
            ) else { continue }

            for url in items.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                let name = url.lastPathComponent
                if ignoredNames.contains(name.lowercased()) || name.hasPrefix("._") { continue }
                guard let vals = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]),
                      vals.isRegularFile == true else { continue }
                let size = vals.fileSize ?? 0
                let mtime = Int(vals.contentModificationDate?.timeIntervalSince1970 ?? 0)
                let fp = "\(sub.rawValue)/\(name)#\(size)#\(mtime)"
                results.append(FolderFileCandidate(folder: sub, url: url, fileName: name, fingerprint: fp))
            }
        }
        return results
    }

    // Only a missing file represents a first launch. All other failures block autosave.
    func loadWorkspace() throws -> TavernWorkspaceData? {
        if let sharded = try loadShardedWorkspace() {
            return sharded
        }
        let data: Data
        do { data = try Data(contentsOf: workspaceFileURL) }
        catch CocoaError.fileReadNoSuchFile { return nil }
        return try Self.decodeWorkspaceFile(TavernWorkspaceData.self, data: data)
    }

    func saveWorkspace(_ workspace: TavernWorkspaceData) throws {
        ensureDedicatedFolderStructure()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(workspace)
        try data.write(to: workspaceFileURL, options: [.atomic])
    }

    @discardableResult
    func saveMedia(_ data: Data, preferredExtension: String = "png") -> String? {
        ensureDedicatedFolderStructure()
        let cleanExt = preferredExtension.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let ext = cleanExt.isEmpty ? "png" : cleanExt
        guard Self.isMediaName(ext) else { return nil }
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
        ensureDedicatedFolderStructure()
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
        guard let name = fileName, Self.isMediaName(name) else { return nil }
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
        let wsSize = computeWorkspaceDiskBytes()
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
        let dropCount = listDropFolderCandidates().count
        return StorageStats(workspaceBytes: wsSize, mediaBytes: mediaTotal, mediaFileCount: count, dropFolderFileCount: dropCount)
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

    func backupWorkspace(_ workspace: TavernWorkspaceData, includeAPIKeys: Bool, includeGalleryInBackup: Bool) -> TavernWorkspaceData {
        var sanitized = workspace
        sanitized.localDrafts = nil
        if !includeAPIKeys {
            // Custom URLs, headers and JSON templates can all contain literal credentials.
            sanitized.mediaServices = MediaServices()
            sanitized.apiConnections = sanitized.apiConnections.map { conn in
                var copy = conn
                copy.apiKey = ""
                copy.customHeaders = [:]
                // Custom endpoints can also contain credentials in the path, user info or query.
                if var url = URLComponents(string: copy.baseURL), url.host != nil {
                    url.user = nil
                    url.password = nil
                    url.query = nil
                    url.fragment = nil
                    if !["", "/", "/v1", "/v1/", "/v1/chat/completions", "/chat/completions", "/v1beta", "/v1/messages"].contains(url.path) {
                        url.path = ""
                        copy.exactChatEndpoint = false
                    }
                    copy.baseURL = url.string ?? ""
                } else {
                    copy.baseURL = ""
                }
                return copy
            }
        }

        if !includeGalleryInBackup {
            // Preserve gallery photo records referenced by character version slots so version links never dangle on restore.
            let versionPhotoIds = Set((workspace.characters + workspace.deletedCharacters).flatMap { $0.versions.compactMap(\.galleryPhotoId) })
            let versionItems = workspace.gallery.items.filter { versionPhotoIds.contains($0.id) }
            sanitized.gallery = BeautyGallery(items: versionItems, migratedLegacyAssets: workspace.gallery.migratedLegacyAssets)
        }
        return sanitized
    }

    /// Saves a backup copy directly into the visible "私人邻域/备份/" folder and returns its URL.
    func saveBackupToDedicatedFolder(data: Data, fileName: String) throws -> URL {
        ensureDedicatedFolderStructure()
        let safeName = fileName.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: ":", with: "_")
        let target = subfolderURL(.backups).appendingPathComponent(safeName)
        try data.write(to: target, options: [.withoutOverwriting])
        return target
    }

    /// Also saves exported assets into the matching dedicated subfolder so the user can find them directly in the Files app.
    func saveExportFile(data: Data, fileName: String, subfolder: DedicatedSubfolder? = nil) throws -> URL {
        let safeName = fileName.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: ":", with: "_")
        if let folder = subfolder {
            ensureDedicatedFolderStructure()
            let target = subfolderURL(folder).appendingPathComponent(safeName)
            try data.write(to: target, options: [.atomic])
            return target
        }
        return try writeTemporaryExportFile(data: data, fileName: safeName)
    }

    func restoreMedia(from bundle: TavernBackupBundle) {
        var names = Set(bundle.embeddedMediaBase64.keys)
        if let index = bundle.streamedMedia { names.formUnion(index.ranges.keys) }
        for fileName in names where Self.isMediaName(fileName) {
            if let data = try? bundle.mediaBytes(named: fileName) { saveNamedMedia(data, fileName: fileName) }
        }
    }

    func collectReferencedMedia(in workspace: TavernWorkspaceData) -> Set<String> {
        var set = Set(workspace.gallery.items.map(\.fileName))
        for card in workspace.characters + workspace.deletedCharacters {
            set.formUnion(card.versionMedia)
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
        for session in workspace.sessions + workspace.deletedSessions {
            for msg in session.messages {
                for img in msg.imageFileNames { set.insert(img) }
                for files in msg.sceneArt.values { set.formUnion(files) }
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
