import Foundation

/// What a download saves: the quality, the file type and the part of the video, written as "1080|mp4|*60-150".
/// It is kept in the history, so the app can tell when the same thing is asked for again.
/// The same cases are in shared/tests/duplicate-cases.json.
public struct Version: Equatable, Sendable {
    /// The height when it's known. Nil for audio, for "best for any player", and when the site listed no qualities.
    public let height: Int?
    /// "mp4", "mkv", or empty for audio.
    public let container: String
    /// The part to keep, as in --download-sections. Empty for the whole video.
    public let part: String

    /// `best` is the tallest quality the site has, which is what "Best available" saves.
    public init(preset: Preset, best: Int?, container: String, start: String = "", end: String = "") {
        height = preset.isAudio || preset.id == "video-compat" ? nil : preset.height ?? best
        self.container = preset.isAudio ? "" : container == "mkv" ? "mkv" : "mp4"
        if case .range(let spec) = ArgumentBuilder.section(start: start, end: end) { part = spec } else { part = "" }
    }

    public init?(_ text: String) {
        let bits = text.components(separatedBy: "|")
        guard bits.count == 3 else { return nil }
        height = Int(bits[0])
        container = bits[1]
        part = bits[2]
    }

    public var text: String { [height.map(String.init) ?? "", container, part].joined(separator: "|") }

    /// A short name for a file's ending: "720p", "4K" or "MP3".
    public func tag(for preset: Preset) -> String {
        if preset.isAudio { return preset.id.replacingOccurrences(of: "audio-", with: "").uppercased() }
        guard let height else { return "" }
        return height >= 4320 ? "8K" : height >= 2160 ? "4K" : "\(height)p"
    }

    /// True when both are the same quality, type and part. Without a height on both sides, the presets have to match.
    public func isSame(as other: Version, preset: String, otherPreset: String) -> Bool {
        guard container == other.container, part == other.part else { return false }
        if let height, let theirs = other.height { return height == theirs }
        return preset == otherPreset
    }
}

extension HistoryEntry {
    /// What was saved. For downloads made before versions were recorded, it goes by the preset and the file's type.
    public func savedVersion(_ presets: PresetFile) -> Version {
        Version(version) ?? Version(preset: presets.preset(id: format), best: nil,
                                    container: path.lowercased().hasSuffix(".mkv") ? "mkv" : "mp4")
    }
}

public enum FileNames {
    /// An ending no file in the folder has yet: " (720p)" if there's a tag, then " (2)", " (3)" and so on.
    public static func freeSuffix(names: [String], stem: String, tag: String) -> String {
        let taken = names.map { $0.lowercased() }
        // The file may be a copy itself: beside "Clip (2)", the next one is "Clip (3)".
        let stems = [stem, stem.replacingOccurrences(of: #" \((\d+p?|[48]K|[A-Z0-9]{3,4})\)$"#, with: "", options: .regularExpression)]
        func free(_ suffix: String) -> Bool {
            let starts = stems.map { ($0 + suffix + ".").lowercased() }
            return !taken.contains { name in starts.contains { name.hasPrefix($0) } }
        }
        if !tag.isEmpty, free(" (\(tag))") { return " (\(tag))" }
        var n = 2
        while !free(" (\(n))") { n += 1 }
        return " (\(n))"
    }

    /// The same, looking in the folder where `path` is.
    public static func freeSuffix(besides path: String, tag: String) -> String {
        let url = URL(fileURLWithPath: path)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path)) ?? []
        return freeSuffix(names: names, stem: url.deletingPathExtension().lastPathComponent, tag: tag)
    }

    /// Puts a finished download in an older file's place, with any subtitle files that came with it.
    /// Nothing happens to the old file before the new one is complete. Returns where the new file is.
    public static func replace(_ old: String, with new: String) throws -> String {
        let fm = FileManager.default
        let oldURL = URL(fileURLWithPath: old), newURL = URL(fileURLWithPath: new)
        let oldStem = oldURL.deletingPathExtension().lastPathComponent, newStem = newURL.deletingPathExtension().lastPathComponent
        let folder = oldURL.deletingLastPathComponent(), newFolder = newURL.deletingLastPathComponent()
        guard oldURL.path != newURL.path else { return new }
        // The new file may be of another type (an .mp4 for a .webm). Never touch a file of that name the user wasn't asked about.
        var stem = oldStem
        if newURL.pathExtension.lowercased() != oldURL.pathExtension.lowercased(),
           fm.fileExists(atPath: folder.appendingPathComponent(stem + "." + newURL.pathExtension).path) {
            stem += freeSuffix(besides: old, tag: "")
        }
        let target = folder.appendingPathComponent(stem + "." + newURL.pathExtension)
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        if fm.fileExists(atPath: oldURL.path) { try fm.removeItem(at: oldURL) }
        try fm.moveItem(at: newURL, to: target)
        for name in (try? fm.contentsOfDirectory(atPath: newFolder.path)) ?? [] where name.hasPrefix(newStem + ".") {
            let side = folder.appendingPathComponent(stem + name.dropFirst(newStem.count))
            try? fm.removeItem(at: side)
            try? fm.moveItem(at: newFolder.appendingPathComponent(name), to: side)
        }
        return target.path
    }
}
