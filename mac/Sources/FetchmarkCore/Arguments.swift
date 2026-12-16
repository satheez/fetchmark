import Foundation

/// What to download and where.
public struct DownloadRequest: Sendable, Equatable {
    public var url: String
    public var presetID: String
    public var folder: String
    public var template: String
    public var subtitles: String          // "off", "embed" or "srt"
    public var subtitleLanguage: String
    public var noPlaylist: Bool

    public init(url: String, presetID: String, folder: String, template: String,
                subtitles: String, subtitleLanguage: String, noPlaylist: Bool) {
        self.url = url
        self.presetID = presetID
        self.folder = folder
        self.template = template
        self.subtitles = subtitles
        self.subtitleLanguage = subtitleLanguage
        self.noPlaylist = noPlaylist
    }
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

    public func download(_ r: DownloadRequest, ffmpeg: String, deno: String?) -> [String] {
        let preset = presets.preset(id: r.presetID)
        var a = ["--ignore-config", "--newline", "--progress", "--no-simulate", "--no-mtime", "--encoding", "utf-8",
                 "--progress-template", progress.progressTemplate,
                 "--print", progress.donePrint,
                 "--ffmpeg-location", ffmpeg]
        if let deno { a += ["--js-runtimes", "deno:" + deno] }
        if r.noPlaylist { a.append("--no-playlist") }
        a += ["-P", r.folder, "-o", safeTemplate(r.template), "-f", preset.format]
        a += preset.args
        if r.subtitles == "embed" && !preset.isAudio {
            a += ["--write-subs", "--write-auto-subs", "--sub-langs", r.subtitleLanguage, "--embed-subs"]
        } else if r.subtitles == "srt" {
            a += ["--write-subs", "--write-auto-subs", "--sub-langs", r.subtitleLanguage, "--convert-subs", "srt"]
        }
        a += ["--", r.url]
        return a
    }

    public func info(url: String, deno: String?, noPlaylist: Bool) -> [String] {
        var a = ["--ignore-config", "--no-warnings", "--encoding", "utf-8", "--dump-single-json", "--flat-playlist"]
        if let deno { a += ["--js-runtimes", "deno:" + deno] }
        if noPlaylist { a.append("--no-playlist") }
        a += ["--", url]
        return a
    }
}
