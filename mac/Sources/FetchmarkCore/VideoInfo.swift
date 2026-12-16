import Foundation

public struct PlaylistEntry: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let url: String
    public let duration: Double?
}

/// What `yt-dlp --dump-single-json --flat-playlist` says about a link.
/// The same cases are in shared/tests/info-cases.json.
public struct VideoInfo: Sendable, Equatable {
    public let isPlaylist: Bool
    public let id: String
    public let title: String
    public let channel: String?
    public let duration: Double?
    public let thumbnail: String?
    public let url: String?
    public let subtitleLanguages: [String]
    /// The tallest video format, or nil when yt-dlp listed none (playlists, some sites).
    public let maxHeight: Int?
    public let entries: [PlaylistEntry]

    public init(isPlaylist: Bool, id: String, title: String, channel: String?, duration: Double?, thumbnail: String?,
                url: String?, subtitleLanguages: [String], maxHeight: Int?, entries: [PlaylistEntry]) {
        self.isPlaylist = isPlaylist
        self.id = id
        self.title = title
        self.channel = channel
        self.duration = duration
        self.thumbnail = thumbnail
        self.url = url
        self.subtitleLanguages = subtitleLanguages
        self.maxHeight = maxHeight
        self.entries = entries
    }

    public static func parse(_ data: Data) throws -> VideoInfo {
        guard let j = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NSError(domain: "Fetchmark", code: 1, userInfo: [NSLocalizedDescriptionKey: "yt-dlp didn't return video info."])
        }
        return parse(j)
    }

    public static func parse(_ j: [String: Any]) -> VideoInfo {
        func str(_ v: Any?) -> String? {
            guard let s = v as? String, !s.isEmpty else { return nil }
            return s
        }
        func num(_ v: Any?) -> Double? {
            guard let n = v as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() else { return nil }
            return n.doubleValue
        }
        var thumb = str(j["thumbnail"])
        if thumb == nil, let list = j["thumbnails"] as? [[String: Any]] {
            var best: [String: Any]?
            for t in list where str(t["url"]) != nil {
                if best == nil || (num(t["preference"]) ?? 0) >= (num(best?["preference"]) ?? 0) { best = t }
            }
            thumb = str(best?["url"])
        }
        let isPlaylist = (j["_type"] as? String) == "playlist"
        var langs = Set<String>()
        for key in ["subtitles", "automatic_captions"] {
            if let d = j[key] as? [String: Any] { langs.formUnion(d.keys) }
        }
        langs.remove("live_chat")
        var entries: [PlaylistEntry] = []
        if isPlaylist, let list = j["entries"] as? [Any] {
            for case let e as [String: Any] in list {
                let id = str(e["id"]) ?? ""
                var url = str(e["url"])
                if url == nil || url!.range(of: #"^https?://"#, options: [.regularExpression, .caseInsensitive]) == nil {
                    url = id.isEmpty ? nil : "https://www.youtube.com/watch?v=" + id
                }
                guard let url else { continue }
                entries.append(PlaylistEntry(id: id, title: str(e["title"]) ?? id, url: url, duration: num(e["duration"])))
            }
        }
        var maxHeight: Int?
        if let formats = j["formats"] as? [[String: Any]] {
            for f in formats {
                guard let h = num(f["height"]), (f["vcodec"] as? String) != "none" else { continue }
                maxHeight = max(maxHeight ?? 0, Int(h))
            }
        }
        return VideoInfo(
            isPlaylist: isPlaylist,
            id: str(j["id"]) ?? "",
            title: str(j["title"]) ?? str(j["id"]) ?? "",
            channel: str(j["channel"]) ?? str(j["uploader"]),
            duration: num(j["duration"]),
            thumbnail: thumb,
            url: str(j["webpage_url"]) ?? str(j["original_url"]),
            subtitleLanguages: langs.sorted(),
            maxHeight: maxHeight,
            entries: entries
        )
    }
}
