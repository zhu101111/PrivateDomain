import Foundation
import Combine

enum AppLogCategory: String, CaseIterable, Codable, Sendable {
    case llm = "LLM"
    case director = "导演"
    case mvu = "MVU"
    case webview = "前端"
    case system = "系统"

    var icon: String {
        switch self {
        case .llm: return "cpu"
        case .director: return "theatermasks"
        case .mvu: return "slider.horizontal.3"
        case .webview: return "safari"
        case .system: return "gearshape"
        }
    }
}

enum AppLogLevel: String, Codable, Sendable {
    case info = "INFO"
    case warning = "WARN"
    case error = "ERR"
}

struct AppLogEntry: Identifiable, Hashable, Sendable {
    let id: UUID
    let timestamp: Date
    let category: AppLogCategory
    let level: AppLogLevel
    let title: String
    let detail: String

    init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        category: AppLogCategory,
        level: AppLogLevel = .info,
        title: String,
        detail: String = ""
    ) {
        self.id = id
        self.timestamp = timestamp
        self.category = category
        self.level = level
        self.title = title
        self.detail = detail
    }

    var formattedLine: String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        let ts = f.string(from: timestamp)
        if detail.isEmpty {
            return "[\(ts)] [\(level.rawValue)] [\(category.rawValue)] \(title)"
        }
        return "[\(ts)] [\(level.rawValue)] [\(category.rawValue)] \(title) | \(detail)"
    }
}

/// Thread-safe, lightweight runtime ring-buffer logger for API requests, finish_reason cutoffs,
/// Director decisions, MVU variable updates, and WebView status-bar JS diagnostics.
final class AppLogStore: ObservableObject, @unchecked Sendable {
    static let shared = AppLogStore()

    private let lock = NSLock()
    private var storage: [AppLogEntry] = []
    private let maxEntries = 400

    @Published private(set) var entries: [AppLogEntry] = []

    func log(
        _ category: AppLogCategory,
        level: AppLogLevel = .info,
        _ title: String,
        detail: String = ""
    ) {
        let entry = AppLogEntry(
            category: category,
            level: level,
            title: String(title.prefix(240)),
            detail: String(detail.prefix(600))
        )
        lock.lock()
        storage.append(entry)
        if storage.count > maxEntries {
            storage.removeFirst(storage.count - maxEntries)
        }
        let snapshot = storage
        lock.unlock()

        if Thread.isMainThread {
            self.entries = snapshot
        } else {
            DispatchQueue.main.async { [weak self] in
                self?.entries = snapshot
            }
        }
    }

    func snapshotEntries() -> [AppLogEntry] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func exportPlainText(category: AppLogCategory? = nil) -> String {
        let items = snapshotEntries().filter { category == nil || $0.category == category }
        return items.map(\.formattedLine).joined(separator: "\n")
    }

    func clear() {
        lock.lock()
        storage.removeAll(keepingCapacity: true)
        lock.unlock()
        if Thread.isMainThread {
            self.entries = []
        } else {
            DispatchQueue.main.async { [weak self] in
                self?.entries = []
            }
        }
    }
}
