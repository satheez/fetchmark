import Foundation

/// One preset from shared/presets.json: a yt-dlp format choice and its extra options.
public struct Preset: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let kind: String      // "video" or "audio"
    public let label: String     // key in the strings files
    public let help: String?     // key in the strings files, a short note under the label
    public let height: Int?      // for fixed video qualities
    public let format: String
    public let args: [String]
    public let thumbnail: Bool?  // false when the file type can't hold a cover picture

    public var isAudio: Bool { kind == "audio" }
    public var canEmbedThumbnail: Bool { thumbnail ?? true }
    /// Hides 4K for a 1080p video, and so on. Unknown heights show everything.
    public func fits(maxHeight: Int?) -> Bool {
        guard let height, let maxHeight else { return true }
        return height <= maxHeight
    }
    /// How many files yt-dlp downloads for this preset: video and audio separately for video, one for audio.
    public var expectedParts: Int { isAudio ? 1 : 2 }
}

public struct PresetFile: Codable, Sendable {
    public struct Options: Codable, Sendable {
        public let subtitles: [String]
        public let sponsorBlock: [String]
        public let cookieBrowsers: [String]
        public let speedLimits: [String]
    }
    public let version: Int
    public let `default`: String
    public let containers: [String]
    public let presets: [Preset]
    public let options: Options

    public var video: [Preset] { presets.filter { !$0.isAudio } }
    public var audio: [Preset] { presets.filter(\.isAudio) }

    public func preset(id: String) -> Preset {
        presets.first { $0.id == id } ?? presets.first { $0.id == self.default } ?? presets[0]
    }
}

/// One popular site and the addresses it uses, the main one first.
public struct Site: Codable, Hashable, Sendable {
    public let name: String
    public let hosts: [String]
}

/// shared/sites.json
public struct SitesSpec: Codable, Sendable {
    public let listUrl: String
    public let popular: [Site]

    /// The popular site a link belongs to: one of its addresses, or a subdomain of one.
    public func site(of url: String) -> Site? {
        guard let host = Links.split(url)?.host else { return nil }
        return popular.first { $0.hosts.contains { host == $0 || host.hasSuffix("." + $0) } }
    }
}

/// shared/progress.json
public struct ProgressSpec: Codable, Sendable {
    public let progressPrefix: String
    public let donePrefix: String
    public let existsPrefix: String
    public let existsSuffix: String
    public let progressTemplate: String
    public let donePrint: String
    public let postprocessors: [String]
    public let defaultTemplate: String
}

/// shared/errors.json
public struct ErrorRules: Codable, Sendable {
    public struct Rule: Codable, Sendable {
        public let kind: String
        public let message: String
        public let phrases: [String]
    }
    public struct Fallback: Codable, Sendable {
        public let kind: String
        public let message: String
    }
    public let rules: [Rule]
    public let fallback: Fallback
}

/// shared/engine.json: where each part of the engine comes from.
public struct EngineSpec: Codable, Sendable {
    public struct Source: Codable, Sendable {
        public let url: String
        public let sums: String
        public let asset: String
        public let archive: Bool
        public let executable: String
        public let alsoExtract: [String]?
    }
    public let components: [String: [String: Source]]
}

/// Everything in shared/, loaded once.
public struct SharedFiles: Sendable {
    public let directory: URL
    public let presets: PresetFile
    public let progress: ProgressSpec
    public let errors: ErrorRules
    public let engine: EngineSpec
    public let sites: SitesSpec
    public let strings: [String: [String: String]]

    public static func load(from dir: URL) throws -> SharedFiles {
        func read<T: Decodable>(_ name: String, as: T.Type) throws -> T {
            try JSONDecoder().decode(T.self, from: Data(contentsOf: dir.appendingPathComponent(name)))
        }
        var strings: [String: [String: String]] = [:]
        for lang in ["en", "ta"] {
            strings[lang] = try read("strings/\(lang).json", as: [String: String].self)
        }
        return SharedFiles(
            directory: dir,
            presets: try read("presets.json", as: PresetFile.self),
            progress: try read("progress.json", as: ProgressSpec.self),
            errors: try read("errors.json", as: ErrorRules.self),
            engine: try read("engine.json", as: EngineSpec.self),
            sites: try read("sites.json", as: SitesSpec.self),
            strings: strings
        )
    }

    /// The shared/ folder: inside the app bundle, or (when run from the repo) the repo's own shared/.
    public static func locate(bundle: Bundle = .main) -> URL? {
        let fm = FileManager.default
        if let res = bundle.resourceURL?.appendingPathComponent("shared"),
           fm.fileExists(atPath: res.appendingPathComponent("presets.json").path) {
            return res
        }
        var starts: [URL] = [URL(fileURLWithPath: fm.currentDirectoryPath)]
        if let exe = bundle.executableURL { starts.append(exe.deletingLastPathComponent()) }
        for start in starts {
            var dir = start
            for _ in 0..<8 {
                let candidate = dir.appendingPathComponent("shared")
                if fm.fileExists(atPath: candidate.appendingPathComponent("presets.json").path) { return candidate }
                dir.deleteLastPathComponent()
            }
        }
        return nil
    }
}
