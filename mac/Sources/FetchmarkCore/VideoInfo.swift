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

/// One file the site offers, with what decides whether yt-dlp picks it.
public struct SiteFormat: Sendable, Equatable {
    public let width: Double?, height: Double?, fps: Double?, bitrate: Double?
    /// "none" when the file has no picture or no sound; nil when the site didn't say.
    public let vcodec: String?, acodec: String?
    public let ext: String?
    public let preference: Double?
    public let bytes: Double?

    public init(width: Double? = nil, height: Double? = nil, fps: Double? = nil, bitrate: Double? = nil, vcodec: String?, acodec: String?,
                ext: String? = nil, preference: Double? = nil, bytes: Double? = nil) {
        self.width = width
        self.height = height
        self.fps = fps
        self.bitrate = bitrate
        self.vcodec = vcodec
        self.acodec = acodec
        self.ext = ext
        self.preference = preference
        self.bytes = bytes
    }

    var hasVideo: Bool { vcodec != "none" }
    var hasAudio: Bool { acodec != "none" }

    /// The size the site gives, or bitrate × length.
    func size(duration: Double?) -> Double? {
        if let bytes { return bytes }
        guard let bitrate, bitrate > 0, let duration, duration > 0 else { return nil }
        return bitrate * 125 * duration
    }
}

/// Works out what a preset would download, the way yt-dlp chooses, to show its size beforehand.
/// yt-dlp lists formats worst to best, so among equals the last one wins; a video preset's -S puts
/// resolution, frame rate and H.264 first. The same cases are in shared/tests/info-cases.json.
enum SizeEstimator {
    private static let vcodecs = ["^av0?1", #"^vp0?9\.0?2"#, "^vp0?9", "^([hx]265|he?vc?)", "^([hx]264|avc)", "^vp0?8", "^(mp4v|h263)", "^theora"]
    private static let acodecs = ["^[af]lac", "^(wav|aiff)", "^opus", "^(vorbis|ogg)", "^aac", "^mp?4a?", "^mp3", "^ac-?4", "^e-?a?c-?3", "^ac-?3", "^dts"]
    private static let h264 = 4, m4a = 5   // where they are in the lists above

    /// yt-dlp's rank for a codec with "no better than" a limit: the limit is best, then older ones, then newer ones.
    private static func rank(_ list: [String], _ value: String?, limit: Int) -> Double {
        let total = list.count + 3   // yt-dlp's lists end with: unknown, missing, none
        let rank: Int
        if let v = value?.lowercased() {
            if v.hasPrefix("none") { rank = 1 }
            else { rank = list.firstIndex { v.range(of: $0, options: .regularExpression) != nil }.map { total - $0 } ?? 3 }
        } else { rank = 2 }
        return Double(rank <= total - limit ? rank : -rank)
    }

    private static func pick(_ formats: [SiteFormat], height: Int?) -> SiteFormat? {
        func key(_ f: SiteFormat) -> [Double] {
            let res = [f.width, f.height].compactMap { $0 }.filter { $0 > 0 }.min() ?? 0
            return [f.preference ?? -1, height.map { res <= Double($0) } ?? true ? res : -res, f.fps ?? -1,
                    rank(vcodecs, f.vcodec, limit: h264), rank(acodecs, f.acodec, limit: m4a)]
        }
        var best: (SiteFormat, [Double])?
        for f in formats {
            let k = key(f)
            if let (_, b) = best, k.lexicographicallyPrecedes(b) { continue }   // equal: the later one
            best = (f, k)
        }
        return best?.0
    }

    static func chosen(_ preset: Preset, _ formats: [SiteFormat]) -> [SiteFormat]? {
        let video = formats.filter(\.hasVideo), audio = formats.filter { !$0.hasVideo && $0.hasAudio }
        if preset.isAudio {
            // Only audio that is saved as it is has a size to show; a conversion's size isn't known beforehand.
            switch preset.id {
            case "audio-m4a": return audio.last { $0.ext == "m4a" }.map { [$0] }
            case "audio-opus": return audio.last { $0.acodec == "opus" }.map { [$0] }
            default: return nil
            }
        }
        let whole = video.filter(\.hasAudio)
        var a: SiteFormat?, v: SiteFormat?
        if preset.id == "video-compat" {
            func avc(_ list: [SiteFormat]) -> SiteFormat? { list.last { $0.vcodec?.hasPrefix("avc1") == true } }
            if audio.isEmpty {
                v = avc(whole) ?? whole.last ?? video.last
            } else {
                v = avc(video) ?? video.last
                a = (avc(video) == nil ? nil : audio.last { $0.ext == "m4a" }) ?? audio.last
            }
        } else {
            a = pick(audio, height: preset.height)
            v = pick(a != nil || whole.isEmpty ? video : whole, height: preset.height)
        }
        guard let v else { return nil }
        // A file that already has sound isn't joined with another.
        if let a, !v.hasAudio { return [v, a] }
        return [v]
    }

    static func size(_ preset: Preset, _ formats: [SiteFormat], duration: Double?) -> Double? {
        guard let files = chosen(preset, formats) else { return nil }
        var sum = 0.0
        for f in files {
            guard let s = f.size(duration: duration) else { return nil }
            sum += s
        }
        return sum.rounded()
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
    /// Every file on offer, worst to best, as yt-dlp lists them.
    public let formats: [SiteFormat]

    public init(isPlaylist: Bool, id: String, title: String, channel: String?, duration: Double?, thumbnail: String?,
                url: String?, subtitleLanguages: [String], maxHeight: Int?, entries: [PlaylistEntry],
                qualities: [QualityLevel] = [], audioKbps: Int? = nil, formats: [SiteFormat] = []) {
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
        self.formats = formats
    }

    /// About how many bytes a preset would download, or nil when the site doesn't say.
    /// With a start and end, it is that part's share of the whole.
    public func size(of preset: Preset, start: String = "", end: String = "") -> Double? {
        guard !isPlaylist, let whole = SizeEstimator.size(preset, formats, duration: duration) else { return nil }
        guard case .range = ArgumentBuilder.section(start: start, end: end) else { return whole }
        guard let duration, duration > 0 else { return nil }
        let from = min(Double(ArgumentBuilder.parseTime(start) ?? 0), duration)
        let to = min(ArgumentBuilder.parseTime(end).map(Double.init) ?? duration, duration)
        return whole * max(0, to - from) / duration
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
        var offered: [SiteFormat] = []
        if let formats = j["formats"] as? [[String: Any]] {
            for f in formats {
                let given = [num(f["filesize"]), num(f["filesize_approx"])].compactMap { $0 }.first { $0 > 0 }
                offered.append(SiteFormat(width: num(f["width"]), height: num(f["height"]), fps: num(f["fps"]), bitrate: num(f["tbr"]),
                                          vcodec: f["vcodec"] as? String, acodec: f["acodec"] as? String, ext: str(f["ext"]),
                                          preference: num(f["preference"]), bytes: given))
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
            audioKbps: audioKbps.map { Int($0.rounded()) },
            formats: isPlaylist ? [] : offered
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
