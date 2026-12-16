import AppKit
import FetchmarkCore
import SwiftUI

enum Page: String, CaseIterable, Identifiable {
    case download, downloads, history, settings
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .download: return "arrow.down.circle"
        case .downloads: return "list.bullet.rectangle"
        case .history: return "clock.arrow.circlepath"
        case .settings: return "gearshape"
        }
    }
}

/// The app's state: settings, strings, the engine, the queue and the history.
@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    let shared: SharedFiles
    let builder: ArgumentBuilder
    let parser: ProgressParser
    let classifier: ErrorClassifier
    let engine: EngineManager
    let queue: DownloadQueue
    let history: HistoryStore?

    @Published var page: Page = .download
    @Published var strings: Strings
    /// A link handed to the Download page (from "Download again").
    @Published var pendingURL: String?
    @Published var historyVersion = 0

    private let defaults = UserDefaults.standard

    // Settings
    @Published var saveFolder: String { didSet { defaults.set(saveFolder, forKey: "saveFolder") } }
    @Published var defaultPreset: String { didSet { defaults.set(defaultPreset, forKey: "defaultPreset") } }
    @Published var filenameTemplate: String { didSet { defaults.set(filenameTemplate, forKey: "filenameTemplate") } }
    @Published var subtitles: String { didSet { defaults.set(subtitles, forKey: "subtitles") } }
    @Published var subtitleLanguage: String { didSet { defaults.set(subtitleLanguage, forKey: "subtitleLanguage") } }
    @Published var theme: String { didSet { defaults.set(theme, forKey: "theme"); applyTheme() } }
    @Published var language: String {
        didSet { defaults.set(language, forKey: "language"); strings = Strings(table: shared.strings, language: language) }
    }
    @Published var acceptedNotice: Bool { didSet { defaults.set(acceptedNotice, forKey: "acceptedNotice") } }

    private init() {
        guard let dir = SharedFiles.locate(), let files = try? SharedFiles.load(from: dir) else {
            fatalError("Fetchmark's shared files are missing from the app.")
        }
        shared = files
        builder = ArgumentBuilder(presets: files.presets, progress: files.progress)
        parser = ProgressParser(spec: files.progress)
        classifier = ErrorClassifier(rules: files.errors)

        let systemLanguage = Locale.preferredLanguages.first?.hasPrefix("ta") == true ? "ta" : "en"
        let lang = defaults.string(forKey: "language") ?? systemLanguage
        language = lang
        strings = Strings(table: files.strings, language: lang)
        saveFolder = defaults.string(forKey: "saveFolder") ?? Paths.defaultSaveFolder.path
        defaultPreset = defaults.string(forKey: "defaultPreset") ?? files.presets.default
        filenameTemplate = defaults.string(forKey: "filenameTemplate") ?? files.progress.defaultTemplate
        subtitles = defaults.string(forKey: "subtitles") ?? "off"
        subtitleLanguage = defaults.string(forKey: "subtitleLanguage") ?? "en"
        theme = defaults.string(forKey: "theme") ?? "system"
        acceptedNotice = defaults.bool(forKey: "acceptedNotice")

        Paths.ensure(Paths.home)
        history = try? HistoryStore(path: Paths.history.path)
        var engineStrings: () -> Strings = { Strings(table: files.strings, language: "en") }
        engine = EngineManager(spec: files.engine, folder: Paths.engine, strings: { engineStrings() })
        queue = DownloadQueue()
        engineStrings = { [unowned self] in self.strings }
        queue.model = self
        applyTheme()
    }

    func t(_ key: String, _ values: [String: String] = [:]) -> String { strings.t(key, values) }

    var presets: [Preset] { shared.presets.presets }

    func presetLabel(_ id: String) -> String { t(shared.presets.preset(id: id).label) }

    func applyTheme() {
        switch theme {
        case "light": NSApp?.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp?.appearance = NSAppearance(named: .darkAqua)
        default: NSApp?.appearance = nil
        }
    }

    func request(url: String, preset: String, subtitles: String? = nil, subtitleLanguage: String? = nil, noPlaylist: Bool? = nil) -> DownloadRequest {
        DownloadRequest(url: url, presetID: preset, folder: saveFolder, template: filenameTemplate,
                        subtitles: subtitles ?? self.subtitles, subtitleLanguage: subtitleLanguage ?? self.subtitleLanguage,
                        noPlaylist: noPlaylist ?? Links.wantsSingleVideo(url))
    }

    /// Asks yt-dlp about a link.
    func fetchInfo(_ url: String) async throws -> VideoInfo {
        guard engine.isReady else { throw EngineError.message(t("error.engineMissing")) }
        let args = builder.info(url: url, deno: engine.denoPath, noPlaylist: Links.wantsSingleVideo(url))
        let r = try await ProcessRunner.run(engine.ytdlp, args)
        guard r.status == 0, let data = r.output.data(using: .utf8), !data.isEmpty else {
            throw EngineError.message(friendlyError(r.error))
        }
        return try VideoInfo.parse(data)
    }

    func errorKind(_ stderr: String) -> String { classifier.classify(stderr).kind }

    func friendlyError(_ stderr: String) -> String {
        let (_, message) = classifier.classify(stderr)
        let detail = ErrorClassifier.detail(from: stderr)
        return t(message, ["detail": detail.isEmpty ? "yt-dlp stopped." : detail])
    }

    func addToHistory(_ entry: HistoryEntry) {
        try? history?.add(entry)
        historyVersion += 1
    }

    func open(_ path: String) { NSWorkspace.shared.open(URL(fileURLWithPath: path)) }
    func reveal(_ path: String) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }
}
