import Foundation

/// Identifies which heavyweight workspace shards need to be flushed to disk.
struct WorkspaceDirtyFlags: OptionSet, Sendable {
    let rawValue: Int
    static let meta = Self(rawValue: 1 << 0)
    static let characters = Self(rawValue: 1 << 1)
    static let lorebooks = Self(rawValue: 1 << 2)
    static let regex = Self(rawValue: 1 << 3)
    static let sessions = Self(rawValue: 1 << 4)
    static let deletedSessions = Self(rawValue: 1 << 5)
    static let all: Self = [.meta, .characters, .lorebooks, .regex, .sessions, .deletedSessions]
}

/// Lightweight manifest written to `Data/manifest.json` so routine edits never re-encode 40+ MB of lorebooks/regexes.
private struct WorkspaceManifest: Codable, Sendable {
    var layoutVersion: Int = 2
    var schemaVersion: Int
    var sessionIds: [UUID]
    var deletedSessionIds: [UUID]
    var meta: TavernWorkspaceData
}

extension StorageService {
    var manifestFileURL: URL { dataDirectory.appendingPathComponent("manifest.json", isDirectory: false) }
    var shardsDirectoryURL: URL { dataDirectory.appendingPathComponent("shards", isDirectory: true) }
    private var charactersShardURL: URL { shardsDirectoryURL.appendingPathComponent("characters.json", isDirectory: false) }
    private var lorebooksShardURL: URL { shardsDirectoryURL.appendingPathComponent("lorebooks.json", isDirectory: false) }
    private var regexShardURL: URL { shardsDirectoryURL.appendingPathComponent("regexScripts.json", isDirectory: false) }
    private var sessionsDirURL: URL { shardsDirectoryURL.appendingPathComponent("sessions", isDirectory: true) }
    private var deletedSessionsDirURL: URL { shardsDirectoryURL.appendingPathComponent("deleted-sessions", isDirectory: true) }

    func ensureShardDirectories() {
        ensureDedicatedFolderStructure()
        try? FileManager.default.createDirectory(at: shardsDirectoryURL, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: sessionsDirURL, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: deletedSessionsDirURL, withIntermediateDirectories: true)
    }

    private func shardURL(forSession id: UUID, deleted: Bool) -> URL {
        (deleted ? deletedSessionsDirURL : sessionsDirURL).appendingPathComponent("\(id.uuidString).json", isDirectory: false)
    }

    /// Reads sharded storage when `Data/manifest.json` exists; returns `nil` when absent so callers fall back to legacy `workspace.json`.
    func loadShardedWorkspace() throws -> TavernWorkspaceData? {
        let manifestData: Data
        do { manifestData = try Data(contentsOf: manifestFileURL) }
        catch CocoaError.fileReadNoSuchFile { return nil }

        let manifest = try Self.decodeWorkspaceFile(WorkspaceManifest.self, data: manifestData)
        var ws = manifest.meta

        if FileManager.default.fileExists(atPath: charactersShardURL.path) {
            let data = try Data(contentsOf: charactersShardURL)
            ws.characters = try Self.decodeWorkspaceFile([CharacterCard].self, data: data)
        }
        if FileManager.default.fileExists(atPath: lorebooksShardURL.path) {
            let data = try Data(contentsOf: lorebooksShardURL)
            ws.lorebooks = try Self.decodeWorkspaceFile([Lorebook].self, data: data)
        }
        if FileManager.default.fileExists(atPath: regexShardURL.path) {
            let data = try Data(contentsOf: regexShardURL)
            ws.regexScripts = try Self.decodeWorkspaceFile([RegexScript].self, data: data)
        }

        var loadedSessions: [ChatSession] = []
        loadedSessions.reserveCapacity(manifest.sessionIds.count)
        for sid in manifest.sessionIds {
            let url = shardURL(forSession: sid, deleted: false)
            if FileManager.default.fileExists(atPath: url.path) {
                let data = try Data(contentsOf: url)
                loadedSessions.append(try Self.decodeWorkspaceFile(ChatSession.self, data: data))
            }
        }
        ws.sessions = loadedSessions

        var loadedDeleted: [ChatSession] = []
        loadedDeleted.reserveCapacity(manifest.deletedSessionIds.count)
        for sid in manifest.deletedSessionIds {
            let url = shardURL(forSession: sid, deleted: true)
            if FileManager.default.fileExists(atPath: url.path) {
                let data = try Data(contentsOf: url)
                loadedDeleted.append(try Self.decodeWorkspaceFile(ChatSession.self, data: data))
            }
        }
        ws.deletedSessions = loadedDeleted
        return ws
    }

    /// Writes only changed shards atomically, keeping routine chat/draft/setting saves in the KB range instead of rewriting 60 MB.
    func saveShardedWorkspace(
        _ workspace: TavernWorkspaceData,
        dirty: WorkspaceDirtyFlags,
        dirtySessionIds: Set<UUID>,
        dirtyDeletedSessionIds: Set<UUID>,
        removedSessionIds: Set<UUID>,
        removedDeletedSessionIds: Set<UUID>
    ) throws {
        ensureShardDirectories()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601

        if dirty.contains(.characters) || !FileManager.default.fileExists(atPath: charactersShardURL.path) {
            try encoder.encode(workspace.characters).write(to: charactersShardURL, options: [.atomic])
        }
        if dirty.contains(.lorebooks) || !FileManager.default.fileExists(atPath: lorebooksShardURL.path) {
            try encoder.encode(workspace.lorebooks).write(to: lorebooksShardURL, options: [.atomic])
        }
        if dirty.contains(.regex) || !FileManager.default.fileExists(atPath: regexShardURL.path) {
            try encoder.encode(workspace.regexScripts).write(to: regexShardURL, options: [.atomic])
        }

        for session in workspace.sessions {
            let url = shardURL(forSession: session.id, deleted: false)
            if dirty.contains(.sessions) || dirtySessionIds.contains(session.id) || !FileManager.default.fileExists(atPath: url.path) {
                try encoder.encode(session).write(to: url, options: [.atomic])
            }
        }
        for sid in removedSessionIds {
            try? FileManager.default.removeItem(at: shardURL(forSession: sid, deleted: false))
        }

        for session in workspace.deletedSessions {
            let url = shardURL(forSession: session.id, deleted: true)
            if dirty.contains(.deletedSessions) || dirtyDeletedSessionIds.contains(session.id) || !FileManager.default.fileExists(atPath: url.path) {
                try encoder.encode(session).write(to: url, options: [.atomic])
            }
        }
        for sid in removedDeletedSessionIds {
            try? FileManager.default.removeItem(at: shardURL(forSession: sid, deleted: true))
        }

        // Write lightweight manifest last so a crash mid-save never points to missing session shards.
        var lightMeta = workspace
        lightMeta.characters = []
        lightMeta.lorebooks = []
        lightMeta.regexScripts = []
        lightMeta.sessions = []
        lightMeta.deletedSessions = []
        let manifest = WorkspaceManifest(
            schemaVersion: workspace.schemaVersion,
            sessionIds: workspace.sessions.map(\.id),
            deletedSessionIds: workspace.deletedSessions.map(\.id),
            meta: lightMeta
        )
        try encoder.encode(manifest).write(to: manifestFileURL, options: [.atomic])
    }

    func computeWorkspaceDiskBytes() -> Int64 {
        let fm = FileManager.default
        if fm.fileExists(atPath: manifestFileURL.path) {
            var total: Int64 = (try? fm.attributesOfItem(atPath: manifestFileURL.path)[.size] as? Int64) ?? 0
            if let enumerator = fm.enumerator(at: shardsDirectoryURL, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey]) {
                for case let url as URL in enumerator {
                    if let vals = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]), vals.isRegularFile == true {
                        total += Int64(vals.fileSize ?? 0)
                    }
                }
            }
            return total
        }
        return (try? fm.attributesOfItem(atPath: workspaceFileURL.path)[.size] as? Int64) ?? 0
    }
}

/// O(1) lookup caches rebuilt only when Swift CoW array buffer identities change.
@MainActor
final class WorkspaceLookupIndex {
    private var lastCharsRef: [CharacterCard]?
    private var lastLorebooksRef: [Lorebook]?
    private var lastRegexRef: [RegexScript]?

    private(set) var charactersById: [UUID: CharacterCard] = [:]
    private(set) var lorebooksById: [UUID: Lorebook] = [:]
    private(set) var regexById: [UUID: RegexScript] = [:]
    private(set) var lorebookOwners: [UUID: [UUID]] = [:]
    private(set) var allBoundLorebookIds: Set<UUID> = []
    private(set) var allBoundRegexIds: Set<UUID> = []
    private(set) var regexByOwner: [UUID: [RegexScript]] = [:]
    private(set) var worldLabels: [String] = []
    private(set) var hasDepthBoundedRegex: Bool = false

    nonisolated static func sameBuffer<T>(_ a: [T], _ b: [T]?) -> Bool {
        guard let b, a.count == b.count else { return false }
        if a.isEmpty { return true }
        let ptrA = a.withUnsafeBufferPointer { $0.baseAddress }
        let ptrB = b.withUnsafeBufferPointer { $0.baseAddress }
        return ptrA == ptrB
    }

    func refresh(characters: [CharacterCard], lorebooks: [Lorebook], regexScripts: [RegexScript]) {
        let charsChanged = !Self.sameBuffer(characters, lastCharsRef)
        let booksChanged = !Self.sameBuffer(lorebooks, lastLorebooksRef)
        let regexChanged = !Self.sameBuffer(regexScripts, lastRegexRef)

        if charsChanged {
            lastCharsRef = characters
            var map = [UUID: CharacterCard](minimumCapacity: characters.count)
            var owners = [UUID: [UUID]]()
            var boundBooks = Set<UUID>()
            var boundRegex = Set<UUID>()
            var labels = Set<String>()
            for card in characters {
                map[card.id] = card
                if let wl = card.normalizedWorldLabel { labels.insert(wl) }
                var cardSeenBooks = Set<UUID>()
                for ver in card.allVersions {
                    for lid in ver.allBoundLorebookIds {
                        boundBooks.insert(lid)
                        if cardSeenBooks.insert(lid).inserted {
                            owners[lid, default: []].append(card.id)
                        }
                    }
                    for rid in ver.embeddedRegexIds {
                        boundRegex.insert(rid)
                    }
                }
            }
            charactersById = map
            lorebookOwners = owners
            allBoundLorebookIds = boundBooks
            allBoundRegexIds = boundRegex
            worldLabels = labels.sorted()
        }

        if booksChanged {
            lastLorebooksRef = lorebooks
            var map = [UUID: Lorebook](minimumCapacity: lorebooks.count)
            for book in lorebooks {
                map[book.id] = book
            }
            lorebooksById = map
        }
        if charsChanged || booksChanged {
            var labels = Set<String>()
            for card in characters {
                if let wl = card.normalizedWorldLabel { labels.insert(wl) }
            }
            for book in lorebooks {
                if let wl = book.normalizedWorldLabel { labels.insert(wl) }
            }
            worldLabels = labels.sorted()
        }

        if regexChanged {
            lastRegexRef = regexScripts
            var map = [UUID: RegexScript](minimumCapacity: regexScripts.count)
            var byOwner = [UUID: [RegexScript]]()
            var depthBounded = false
            for script in regexScripts {
                map[script.id] = script
                if let oid = script.ownerCharacterId {
                    byOwner[oid, default: []].append(script)
                }
                if !depthBounded && !script.disabled && (!script.promptOnly || script.markdownOnly) && (script.minDepth != nil || script.maxDepth != nil) {
                    depthBounded = true
                }
            }
            regexById = map
            regexByOwner = byOwner
            hasDepthBoundedRegex = depthBounded
        }
    }
}
