import SwiftUI
import AVFoundation

enum StudioFolder {
    static let key = "studio.folder.v1"
    enum Issue: LocalizedError {
        case folder, missing
        var errorDescription: String? {
            switch self {
            case .folder: return "请选择「我的 iPhone → 媒体魔盒 → 角色制卡」。若找不到，先打开一次新版媒体魔盒。"
            case .missing: return "素材已移走、格式不支持或大于 96 MB，请从魔盒重新带回。"
            }
        }
    }

    static func access<T>(_ selection: URL? = nil, read: (URL) throws -> T) throws -> T {
        var stale = false
        let folder: URL
        if let selection { folder = selection }
        else {
            guard let bookmark = UserDefaults.standard.data(forKey: key),
                  let resolved = try? URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
            else { throw Issue.folder }
            folder = resolved
        }
        let active = folder.startAccessingSecurityScopedResource()
        defer { if active { folder.stopAccessingSecurityScopedResource() } }
        guard folder.isFileURL, folder.lastPathComponent == StudioBridge.folderName,
              FileManager.default.fileExists(atPath: folder.appendingPathComponent(StudioBridge.marker).path) else { throw Issue.folder }
        if selection != nil || stale {
            let data = try folder.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
            UserDefaults.standard.set(data, forKey: key)
        }
        return try read(folder)
    }

    static func copy(_ name: String) throws -> URL {
        try access { root in
            guard StudioBridge.file(name) else { throw Issue.missing }
            let file = root.appendingPathComponent(name)
            let attrs = try file.resourceValues(forKeys: [.fileSizeKey,.isSymbolicLinkKey,.isRegularFileKey])
            guard attrs.isRegularFile == true, attrs.isSymbolicLink != true, let n = attrs.fileSize,
                  (1...100663296).contains(n) else { throw Issue.missing }
            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension(file.pathExtension)
            try FileManager.default.copyItem(at: file, to: tmp)
            return tmp
        }
    }
    static func recent(_ selection: URL?) throws -> [StudioItem] {
        try access(selection) { folder in
            let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey,.creationDateKey,.isSymbolicLinkKey,.isRegularFileKey])
            let ordered: [(URL,Date,Int)] = files.compactMap { u in
                guard StudioBridge.file(u.lastPathComponent),
                      let a = try? u.resourceValues(forKeys: [.fileSizeKey,.creationDateKey,.isSymbolicLinkKey,.isRegularFileKey]),
                      a.isRegularFile == true, a.isSymbolicLink != true, let bytes = a.fileSize, (1...100663296).contains(bytes) else { return nil }
                return (u, a.creationDate ?? .distantPast, bytes)
            }
            return ordered.sorted { $0.1 > $1.1 }.prefix(40).map { u,_,n in
                let preview = StudioItem.image(u, size: 180)?.jpegData(compressionQuality: 0.68)
                return StudioItem(name: u.lastPathComponent, ext: u.pathExtension, bytes: n, thumb: preview)
            }
        }
    }
}

@MainActor
final class StudioLocal: ObservableObject {
    @Published var items: [StudioItem] = []
    @Published var status = ""
    @Published var loading = false
    @Published var choose = false
    @Published var received: URL?
    @Published var linked = UserDefaults.standard.data(forKey: StudioFolder.key) != nil
    private var queued: String?
    func ask(_ target: URL? = nil) {
        guard let url = StudioBridge.handoff(target) else { status = "链接不受支持"; return }
        UIApplication.shared.open(url, options: [:]) { success in
            if !success { self.status = "请在本机安装新版媒体魔盒" }
        }
    }
    func refresh(_ selection: URL? = nil) {
        let name = UserDefaults.standard.string(forKey: StudioBridge.incoming) ?? ""
        if !name.isEmpty { queued = name }
        if loading { return }
        guard linked || selection != nil else {
            if queued != nil { choose = true }
            return
        }
        loading = true
        Task {
            defer { loading = false }
            do {
                let list = try await Task.detached { try StudioFolder.recent(selection) }.value
                linked = true; items = list; status = ""
                if let file = queued {
                    queued = nil
                    let copy = try await Task.detached { try StudioFolder.copy(file) }.value
                    received = copy
                    if UserDefaults.standard.string(forKey: StudioBridge.incoming) == file { UserDefaults.standard.removeObject(forKey: StudioBridge.incoming) }
                }
            } catch StudioFolder.Issue.folder {
                linked = false; status = StudioFolder.Issue.folder.localizedDescription
                if selection == nil { choose = true }
            } catch { status = error.localizedDescription }
        }
    }
    func fetch(_ name: String) {
        guard !loading else { return }
        loading = true
        Task {
            defer { loading = false }
            do { received = try await Task.detached { try StudioFolder.copy(name) }.value }
            catch { status = error.localizedDescription }
        }
    }
}

struct StudioSnapshot: Codable {
    let draft: StudioResearch
    let query: String
    let avatar: Data?
    let connection: UUID?
    let media: [String]
    var notebook: StudioNotebook? = nil
    var savedAt = Date()
    private static var url: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("card-studio-v1.json")
    }
    func write() throws {
        try JSONEncoder().encode(self).write(to: Self.url, options: [.atomic, .completeFileProtection])
    }
    static func load() -> StudioSnapshot? {
        guard let data = try? Data(contentsOf: url), let snapshot = try? JSONDecoder().decode(Self.self, from: data),
              Date().timeIntervalSince(snapshot.savedAt) < 86400 else { return nil }
        return snapshot
    }
    static func clear() { try? FileManager.default.removeItem(at: url) }
}
