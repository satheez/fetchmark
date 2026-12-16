import Foundation

/// One preset from shared/presets.json: a yt-dlp format choice and its extra options.
public struct Preset: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let kind: String      // "video" or "audio"
    public let label: String     // key in the strings files
    public let format: String
    public let args: [String]

    public var isAudio: Bool { kind == "audio" }
    /// How many files yt-dlp downloads for this preset: video and audio separately for video, one for audio.
    public var expectedParts: Int { isAudio ? 1 : 2 }
}

public struct PresetFile: Codable, Sendable {
    public let version: Int
    public let `default`: String
    public let presets: [Preset]

    public func preset(id: String) -> Preset {
        presets.first { $0.id == id } ?? presets.first { $0.id == self.default } ?? presets[0]
    }
}

/// shared/progress.json
public struct ProgressSpec: Codable, Sendable {
    public let progressPrefix: String
    public let donePrefix: String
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
