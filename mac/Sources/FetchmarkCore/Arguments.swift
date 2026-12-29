import Foundation

/// What to download, where, and how.
public struct DownloadRequest: Codable, Sendable, Equatable {
    public var url: String
    public var presetID: String
    public var folder: String
    public var template: String
    public var container: String = "mp4"       // "mp4" or "mkv", for video
    public var subtitles: String = "off"       // "off", "embed" or "srt"
    public var subtitleLanguages: String = "en" // codes separated by commas
    public var autoSubtitles: Bool = true
    public var sectionStart: String = ""
    public var sectionEnd: String = ""
    public var sponsorBlock: String = "off"     // "off", "mark" or "remove"
    public var embedExtras: Bool = false
    public var cookiesBrowser: String = ""
    public var speedLimit: String = ""
    public var proxy: String = ""
    public var noPlaylist: Bool = true
    /// Added to the file's name for a second copy, like " (720p)". Empty for most downloads.
    public var suffix: String = ""

    /// A part of a video is fetched in one go by FFmpeg, which can't carry on where it stopped.
    public var canResume: Bool {
        if case .range = ArgumentBuilder.section(start: sectionStart, end: sectionEnd) { return false }
        return true
    }

    public init(url: String, presetID: String, folder: String, template: String) {
        self.url = url
        self.presetID = presetID
        self.folder = folder
        self.template = template
    }
}

/// The part of a video to keep.
public enum Section: Equatable, Sendable {
    case whole
    case range(String)   // "*start-end" for --download-sections
    case invalid
}

/// Builds yt-dlp's options as a list (never one shell string, so a link can't add commands).
/// The same cases are in shared/tests/argument-cases.json.
public struct ArgumentBuilder: Sendable {
    public let presets: PresetFile
    public let progress: ProgressSpec

    public init(presets: PresetFile, progress: ProgressSpec) {
        self.presets = presets
        self.progress = progress
    }

    public func safeTemplate(_ template: String) -> String {
        let t = template.trimmingCharacters(in: .whitespacesAndNewlines)
        return (t.isEmpty || t.contains("..")) ? progress.defaultTemplate : t
    }

    /// Puts an ending before the file type: "%(title)s.%(ext)s" → "%(title)s (2).%(ext)s".
    public func withSuffix(_ template: String, _ suffix: String) -> String {
        let t = safeTemplate(template)
        guard let r = t.range(of: ".%(ext)s", options: .backwards) else { return t + suffix }
        return String(t[..<r.lowerBound]) + suffix + String(t[r.lowerBound...])
    }

    // MARK: Checking what the user typed

    private static func matches(_ s: String, _ pattern: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (0..<m.numberOfRanges).map { i in
            Range(m.range(at: i), in: s).map { String(s[$0]) } ?? ""
        }
    }

    /// "90", "1:30" or "1:02:45" → seconds. Empty → nil. Anything else → -1.
    public static func parseTime(_ text: String) -> Int? {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return nil }
        if let m = matches(s, #"^(\d{1,6})$"#) { return Int(m[1])! }
        if let m = matches(s, #"^(\d{1,4}):([0-5]\d)$"#) { return Int(m[1])! * 60 + Int(m[2])! }
        if let m = matches(s, #"^(\d{1,3}):([0-5]\d):([0-5]\d)$"#) { return Int(m[1])! * 3600 + Int(m[2])! * 60 + Int(m[3])! }
        return -1
    }

    public static func section(start: String, end: String) -> Section {
        let a = parseTime(start), b = parseTime(end)
        if a == -1 || b == -1 { return .invalid }
        if a == nil && b == nil { return .whole }
        let from = a ?? 0
        if let b, b <= from { return .invalid }
        if from == 0 && b == nil { return .whole }
        return .range("*\(from)-\(b.map(String.init) ?? "inf")")
    }

    public static func cleanLanguages(_ text: String) -> String {
        var out: [String] = []
        for raw in text.split(separator: ",", omittingEmptySubsequences: false) {
            let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if matches(t, #"^[A-Za-z0-9][A-Za-z0-9_-]{0,19}$"#) != nil && !out.contains(t) { out.append(t) }
        }
        return out.isEmpty ? "en" : out.joined(separator: ",")
    }

    public static func cleanSpeed(_ text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return matches(t, #"^[1-9]\d{0,5}(\.\d{1,2})?[KMG]?$"#) != nil ? t : nil
    }

    public static func cleanProxy(_ text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let re = try? NSRegularExpression(pattern: #"^(https?|socks4a?|socks5h?)://\S+$"#, options: .caseInsensitive),
              re.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) != nil else { return nil }
        return t
    }

    public func cleanBrowser(_ text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return presets.options.cookieBrowsers.contains(t) ? t : nil
    }

    // MARK: Option lists

    public func download(_ r: DownloadRequest, ffmpeg: String, deno: String?) -> [String] {
        let preset = presets.preset(id: r.presetID)
        // --print would silence yt-dlp, and with it the lines that say it is joining or converting.
        // Five progress lines a second are plenty; a fast connection would otherwise bring thousands.
        var a = ["--ignore-config", "--newline", "--no-quiet", "--progress", "--progress-delta", "0.2", "--no-simulate", "--no-mtime", "--encoding", "utf-8",
                 "--progress-template", progress.progressTemplate,
                 "--print", progress.donePrint,
                 "--ffmpeg-location", ffmpeg]
        if let deno { a += ["--js-runtimes", "deno:" + deno] }
        if let b = cleanBrowser(r.cookiesBrowser) { a += ["--cookies-from-browser", b] }
        if let p = Self.cleanProxy(r.proxy) { a += ["--proxy", p] }
        if let s = Self.cleanSpeed(r.speedLimit) { a += ["-r", s] }
        if r.noPlaylist { a.append("--no-playlist") }
        a += ["-P", r.folder, "-o", withSuffix(r.template, r.suffix), "-f", preset.format]
        a += preset.args
        if !preset.isAudio {
            // A site may offer one file that needs no merging, so MKV is also asked for by remuxing (it holds any codec).
            let container = presets.containers.contains(r.container) ? r.container : presets.containers[0]
            a += ["--merge-output-format", container]
            if container == "mkv" { a += ["--remux-video", "mkv"] }
        }
        var subs = ["--write-subs"]
        if r.autoSubtitles { subs.append("--write-auto-subs") }
        subs += ["--sub-langs", Self.cleanLanguages(r.subtitleLanguages)]
        if r.subtitles == "embed" && !preset.isAudio {
            a += subs + ["--embed-subs"]
        } else if r.subtitles == "srt" {
            a += subs + ["--convert-subs", "srt"]
        }
        if r.embedExtras {
            a += ["--embed-metadata", "--embed-chapters"]
            if preset.canEmbedThumbnail { a.append("--embed-thumbnail") }
        }
        if r.sponsorBlock == "mark" { a += ["--sponsorblock-mark", "all"] }
        if r.sponsorBlock == "remove" { a += ["--sponsorblock-remove", "default"] }
        if case .range(let spec) = Self.section(start: r.sectionStart, end: r.sectionEnd) {
            a += ["--download-sections", spec, "--force-keyframes-at-cuts"]
        }
        a += ["--", r.url]
        return a
    }

    public func info(url: String, deno: String?, noPlaylist: Bool, cookiesBrowser: String = "", proxy: String = "") -> [String] {
        var a = ["--ignore-config", "--no-warnings", "--encoding", "utf-8", "--dump-single-json", "--flat-playlist",
                 // Only sites yt-dlp has its own extractor for: any other link fails at once, before going online.
                 "--use-extractors", "default,-generic"]
        if let deno { a += ["--js-runtimes", "deno:" + deno] }
        if let b = cleanBrowser(cookiesBrowser) { a += ["--cookies-from-browser", b] }
        if let p = Self.cleanProxy(proxy) { a += ["--proxy", p] }
        if noPlaylist { a.append("--no-playlist") }
        a += ["--", url]
        return a
    }
}
