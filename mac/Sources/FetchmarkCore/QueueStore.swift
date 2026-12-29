import Foundation

/// A download that isn't finished, as it is kept between launches.
public struct SavedDownload: Codable, Equatable, Sendable {
    public var request: DownloadRequest
    public var title: String
    public var thumbnail: String?
    public var duration: Double?
    /// The tallest quality the site had, when it was known.
    public var best: Int?
    /// How far it got, 0…1.
    public var fraction: Double?
    public var size: Double?
    /// The bytes it has so far.
    public var downloaded: Double?
    /// True once some of it has been downloaded.
    public var started: Bool
    /// The file this download takes the place of, when the user chose Replace.
    public var replaces: String?
    /// Why it stopped, when it failed.
    public var error: String?
    public var errorKind: String?

    public init(request: DownloadRequest, title: String, thumbnail: String? = nil, duration: Double? = nil, best: Int? = nil,
                fraction: Double? = nil, size: Double? = nil, downloaded: Double? = nil, started: Bool = false, replaces: String? = nil,
                error: String? = nil, errorKind: String? = nil) {
        self.request = request
        self.title = title
        self.thumbnail = thumbnail
        self.duration = duration
        self.best = best
        self.fraction = fraction
        self.size = size
        self.downloaded = downloaded
        self.started = started
        self.replaces = replaces
        self.error = error
        self.errorKind = errorKind
    }
}

/// Keeps the unfinished downloads in a small file, so they are still there after Fetchmark or the computer stops.
/// The sign-in browser, proxy and speed limit aren't written: they come from Settings when a download starts.
public struct QueueStore: Sendable {
    public let file: URL

    public init(file: URL) { self.file = file }

    public func load() -> [SavedDownload] {
        guard let data = try? Data(contentsOf: file) else { return [] }
        return (try? JSONDecoder().decode([SavedDownload].self, from: data)) ?? []
    }

    public func save(_ items: [SavedDownload]) {
        guard !items.isEmpty else { try? FileManager.default.removeItem(at: file); return }
        let clean = items.map { item in
            var i = item
            i.request.cookiesBrowser = ""
            i.request.proxy = ""
            i.request.speedLimit = ""
            return i
        }
        guard let data = try? JSONEncoder().encode(clean) else { return }
        try? data.write(to: file, options: .atomic)
    }
}
