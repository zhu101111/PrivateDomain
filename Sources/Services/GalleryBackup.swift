import Foundation

// Keep the v1 JSON schema. One unescaped Base64 value per line lets recovery index
// a mapped file without asking JSONDecoder to materialize the entire media library.
struct BackupMediaIndex: Sendable {
    static let prefix = Data("{\"embeddedMediaBase64\":{\n".utf8)
    static let separator = Data("\n},\n".utf8)
    let data: Data
    let ranges: [String: Range<Int>]

    static func open(_ data: Data) throws -> TavernBackupBundle {
        var cursor = prefix.count
        var ranges = [String: Range<Int>]()
        let delimiter = Data(":\"".utf8)
        let nextLine = Data("\n".utf8)
        while cursor < data.count {
            guard let line = data.range(of: nextLine, in: cursor..<data.count) else { throw WorkspaceError.invalid }
            let end = line.lowerBound
            if end != cursor {
                let comma = data[end - 1] == 44
                let last = end - (comma ? 2 : 1)
                guard last > cursor, data[last] == 34,
                      let split = data.range(of: delimiter, in: cursor..<last),
                      let name = try? JSONDecoder().decode(String.self, from: data[cursor..<split.lowerBound]),
                      StorageService.isMediaName(name), ranges[name] == nil else { throw WorkspaceError.media }
                ranges[name] = split.upperBound..<last
                if comma { cursor = line.upperBound; continue }
            }
            guard data[end...].starts(with: separator) else { throw WorkspaceError.invalid }
            let header = Data([123]) + data[(end + separator.count)...]
            var bundle = try StorageService.decodeWorkspaceFile(TavernBackupBundle.self, data: header)
            bundle.streamedMedia = BackupMediaIndex(data: data, ranges: ranges)
            return bundle
        }
        throw WorkspaceError.invalid
    }
}

extension TavernBackupBundle {
    func mediaBytes(named name: String) throws -> Data? {
        if let encoded = embeddedMediaBase64[name] {
            guard let bytes = Data(base64Encoded: encoded) else { throw WorkspaceError.media }
            return bytes
        }
        guard let index = streamedMedia, let range = index.ranges[name] else { return nil }
        guard let bytes = Data(base64Encoded: index.data[range]) else { throw WorkspaceError.media }
        return bytes
    }
}

private struct BackupHeader: Encodable {
    let format = "privatedomain_backup_v1"
    let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.2.0"
    let exportedAt = Date()
    let includesAPIKeys: Bool
    let workspace: TavernWorkspaceData
}

extension StorageService {
    func exportBackupData(workspace: TavernWorkspaceData, includeAPIKeys: Bool,
                          includeGalleryInBackup: Bool = false) throws -> Data {
        let temp = fileURLForBackup(in: FileManager.default.temporaryDirectory)
        defer { try? FileManager.default.removeItem(at: temp) }
        try writeBackup(to: temp, workspace: workspace, keys: includeAPIKeys, gallery: includeGalleryInBackup)
        return try Data(contentsOf: temp, options: .alwaysMapped)
    }

    func exportBackupFile(workspace: TavernWorkspaceData, includeAPIKeys: Bool,
                          includeGalleryInBackup: Bool = false) throws -> URL {
        let destination = fileURLForBackup(in: subfolderURL(.backups))
        let temporary = destination.appendingPathExtension("partial")
        defer { try? FileManager.default.removeItem(at: temporary) }
        try writeBackup(to: temporary, workspace: workspace, keys: includeAPIKeys, gallery: includeGalleryInBackup)
        try FileManager.default.moveItem(at: temporary, to: destination)
        return destination
    }

    private func fileURLForBackup(in folder: URL) -> URL {
        let date = DateFormatter()
        date.dateFormat = "yyyyMMdd_HHmmss"
        return folder.appendingPathComponent("PrivateDomain_Backup_\(date.string(from: Date()))_\(UUID().uuidString.prefix(8)).json")
    }

    private func writeBackup(to url: URL, workspace: TavernWorkspaceData, keys: Bool, gallery: Bool) throws {
        let saved = backupWorkspace(workspace, includeAPIKeys: keys, includeGalleryInBackup: gallery)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let header = try encoder.encode(BackupHeader(includesAPIKeys: keys, workspace: saved))
        var originals = Set(saved.gallery.items.map(\.fileName))
        for root in saved.characters + saved.deletedCharacters {
            originals.formUnion(root.versionMedia)
        }
        try Data().write(to: url, options: .withoutOverwriting)
        let output = try FileHandle(forWritingTo: url)
        defer { try? output.close() }
        try output.write(contentsOf: BackupMediaIndex.prefix)
        var first = true
        for name in collectReferencedMedia(in: saved).sorted() {
            guard let file = mediaURL(for: name) else {
                if originals.contains(name) { throw WorkspaceError.media }
                continue
            }
            let length = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard length > 0, length <= 8 * 1024 * 1024 || originals.contains(name) else { continue }
            try autoreleasepool {
                let input = try FileHandle(forReadingFrom: file)
                defer { try? input.close() }
                if !first { try output.write(contentsOf: Data(",\n".utf8)) }
                first = false
                try output.write(contentsOf: encoder.encode(name))
                try output.write(contentsOf: Data(":\"".utf8))
                var read = 0
                while read < length {
                    // All chunks except the last end on a Base64 triplet boundary.
                    let count = min(192 * 1024, length - read)
                    try autoreleasepool {
                        guard let chunk = try input.read(upToCount: count), chunk.count == count else {
                            throw WorkspaceError.media
                        }
                        try output.write(contentsOf: chunk.base64EncodedData())
                    }
                    read += count
                }
                try output.write(contentsOf: Data([34]))
            }
        }
        try output.write(contentsOf: BackupMediaIndex.separator)
        try output.write(contentsOf: header.dropFirst())
        try output.synchronize()
    }
}
