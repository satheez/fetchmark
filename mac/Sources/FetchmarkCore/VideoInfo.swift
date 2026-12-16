import Foundation

public struct PlaylistEntry: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let url: String
    public let duration: Double?
}

/// One quality the site really offers, named the way video sites do (1080p, 720p), with its best frame rate.
public struct QualityLevel: Sendable, Equatable {
    public let height: Int
    public let fps: Int?
    public init(height: Int, fps: Int?) { self.height = height; self.fps = fps }

    /// The usual names, tallest first.
    public static let tiers = [4320, 2160, 1440, 1080, 720, 480, 360, 240, 144]

    /// Names a format by its size. Sites call a 1920×800 film and a 1080×1920 short "1080p" too,
    /// so either the short side or the long side can reach a tier.
    public static func tier(width: Double?, height: Double) -> Int? {
        let short = width.map { min($0, height) } ?? height
        let long = width.map { max($0, height) } ?? height * 16 / 9
        return tiers.first { t in short >= Double(t) * 0.95 || long >= Double(t) * 16 / 9 * 0.95 }
    }

    /// YouTube names its formats itself, like "1080p60" or "720p".
    static func fromNote(_ note: String?) -> (Int, Int?)? {
        guard let note, let re = try? NSRegularExpression(pattern: #"^(\d{3,4})p(\d{2,3})?"#),
              let m = re.firstMatch(in: note, range: NSRange(note.startIndex..., in: note)),
              let r1 = Range(m.range(at: 1), in: note), let height = Int(note[r1]) else { return nil }
        let fps = Range(m.range(at: 2), in: note).flatMap { Int(note[$0]) }
        return (height, fps)
    }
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
    /// The qualities on offer, tallest first. Empty when yt-dlp listed no formats.
    public let qualities: [QualityLevel]
    /// The best audio bitrate on offer, in kbps.
    public let audioKbps: Int?

    public init(isPlaylist: Bool, id: String, title: String, channel: String?, duration: Double?, thumbnail: String?,
                url: String?, subtitleLanguages: [String], maxHeight: Int?, entries: [PlaylistEntry],
                qualities: [QualityLevel] = [], audioKbps: Int? = nil) {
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
        self.qualities = qualities
        self.audioKbps = audioKbps
    }

    /// The tallest quality by its usual name, like 2160 for 4K.
    public var bestTier: Int? { qualities.first?.height ?? maxHeight.flatMap { QualityLevel.tier(width: nil, height: Double($0)) } }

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
        var fpsByTier: [Int: Int] = [:]
        var tiers = Set<Int>()
        var audioKbps: Double?
        if let formats = j["formats"] as? [[String: Any]] {
            for f in formats {
                let vcodec = f["vcodec"] as? String
                if vcodec == "none" {
                    if let a = f["acodec"] as? String, a != "none", let abr = num(f["abr"]) { audioKbps = max(audioKbps ?? 0, abr) }
                    continue
                }
                guard let h = num(f["height"]) else { continue }
                maxHeight = max(maxHeight ?? 0, Int(h))
                let named = QualityLevel.fromNote(str(f["format_note"]))
                guard let tier = named?.0 ?? QualityLevel.tier(width: num(f["width"]), height: h) else { continue }
                tiers.insert(tier)
                if let fps = named?.1 ?? num(f["fps"]).map({ Int($0.rounded()) }), fps > 0 {
                    fpsByTier[tier] = max(fpsByTier[tier] ?? 0, fps)
                }
            }
        }
        let qualities = tiers.sorted(by: >).map { QualityLevel(height: $0, fps: fpsByTier[$0]) }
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
            entries: entries,
            qualities: qualities,
            audioKbps: audioKbps.map { Int($0.rounded()) }
        )
    }
}

extension Preset {
    /// Shows a fixed quality only when the video has it, so a 1080p video lists no 4K or 1440p.
    /// With no list of formats (playlists, some sites), it goes by the tallest height, or shows everything.
    public func isAvailable(in info: VideoInfo?) -> Bool {
        guard let height else { return true }
        if let info, !info.qualities.isEmpty { return info.qualities.contains { $0.height == height } }
        return fits(maxHeight: info?.maxHeight)
    }
}
