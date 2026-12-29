import Foundation

/// Where Fetchmark keeps its files. FETCHMARK_HOME moves everything (used by the tests and screenshots).
enum Paths {
    static var home: URL {
        if let custom = ProcessInfo.processInfo.environment["FETCHMARK_HOME"], !custom.isEmpty {
            return URL(fileURLWithPath: custom, isDirectory: true)
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Fetchmark", isDirectory: true)
    }

    static var engine: URL { home.appendingPathComponent("engine", isDirectory: true) }
    static var history: URL { home.appendingPathComponent("history.sqlite") }
    /// Downloads that aren't finished.
    static var queue: URL { home.appendingPathComponent("queue.json") }
    /// Icons loaded from the sites themselves (see shared/icons.md).
    static var icons: URL { home.appendingPathComponent("icons", isDirectory: true) }

    static var defaultSaveFolder: URL {
        FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Fetchmark", isDirectory: true)
    }

    static func ensure(_ dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
}
