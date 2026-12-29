import AppKit
import FetchmarkCore
import SwiftUI

/// What the user picked on the Download page.
struct DownloadChoices: Equatable {
    var preset: String
    var container: String
    var subtitles: String
    var subtitleLanguages: [String]
    var autoSubtitles: Bool
    var sectionStart = ""
    var sectionEnd = ""
    var sponsorBlock: String
    var embedExtras: Bool
}

enum Page: String, CaseIterable, Identifiable {
    case download, downloads, history, settings
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .download: return "arrow.down.to.line"
        case .downloads: return "list.bullet"
        case .history: return "clock"
        case .settings: return "slider.horizontal.3"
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
    /// What the Download page shows. It lives here so it stays when you visit another page.
    let home = HomeSession()
    let history: HistoryStore?
    let icons: SiteIcons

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
    @Published var subtitleLanguages: String { didSet { defaults.set(subtitleLanguages, forKey: "subtitleLanguages") } }
    @Published var autoSubtitles: Bool { didSet { defaults.set(autoSubtitles, forKey: "autoSubtitles") } }
    @Published var container: String { didSet { defaults.set(container, forKey: "container") } }
    @Published var embedExtras: Bool { didSet { defaults.set(embedExtras, forKey: "embedExtras") } }
    @Published var sponsorBlock: String { didSet { defaults.set(sponsorBlock, forKey: "sponsorBlock") } }
    @Published var cookiesBrowser: String { didSet { defaults.set(cookiesBrowser, forKey: "cookiesBrowser") } }
    @Published var speedLimit: String { didSet { defaults.set(speedLimit, forKey: "speedLimit") } }
    @Published var proxy: String { didSet { defaults.set(proxy, forKey: "proxy") } }
    /// Sample video for the README pictures.
    @Published var demoInfo: VideoInfo?
    /// For the screenshots: show the "getting video info" card.
    @Published var demoFetching = false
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
        subtitleLanguages = defaults.string(forKey: "subtitleLanguages") ?? "en"
        autoSubtitles = defaults.object(forKey: "autoSubtitles") as? Bool ?? true
        container = defaults.string(forKey: "container") ?? files.presets.containers[0]
        embedExtras = defaults.object(forKey: "embedExtras") as? Bool ?? true
        sponsorBlock = defaults.string(forKey: "sponsorBlock") ?? "off"
        cookiesBrowser = defaults.string(forKey: "cookiesBrowser") ?? ""
        speedLimit = defaults.string(forKey: "speedLimit") ?? ""
        proxy = defaults.string(forKey: "proxy") ?? ""
        acceptedNotice = defaults.bool(forKey: "acceptedNotice")

        Paths.ensure(Paths.home)
        history = try? HistoryStore(path: Paths.history.path)
        var engineStrings: () -> Strings = { Strings(table: files.strings, language: "en") }
        engine = EngineManager(spec: files.engine, folder: Paths.engine, strings: { engineStrings() })
        // The README pictures use sample downloads, which aren't kept.
        let touring = ScreenshotTour.folder != nil
        queue = DownloadQueue(store: touring ? nil : QueueStore(file: Paths.queue))
        icons = SiteIcons(sites: files.sites)
        engineStrings = { [unowned self] in self.strings }
        queue.model = self
        queue.restore()
        icons.restore()
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [queue] _ in
            MainActor.assumeIsolated { queue.shutDown() }
        }
    }

    func t(_ key: String, _ values: [String: String] = [:]) -> String { strings.t(key, values) }

    var presets: [Preset] { shared.presets.presets }

    /// "Video · 1080p", "Audio · MP3".
    func presetLabel(_ id: String) -> String {
        let p = shared.presets.preset(id: id)
        return t(p.isAudio ? "kind.audio" : "kind.video") + " · " + t(p.label)
    }

    /// The download choices that start from Settings and can be changed per download.
    func defaultChoices() -> DownloadChoices {
        DownloadChoices(preset: shared.presets.preset(id: defaultPreset).id, container: container, subtitles: subtitles,
                        subtitleLanguages: subtitleLanguages.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty },
                        autoSubtitles: autoSubtitles, sponsorBlock: sponsorBlock, embedExtras: embedExtras)
    }

    func request(url: String, choices: DownloadChoices? = nil, noPlaylist: Bool? = nil) -> DownloadRequest {
        let c = choices ?? defaultChoices()
        var r = DownloadRequest(url: url, presetID: c.preset, folder: saveFolder, template: filenameTemplate)
        r.container = c.container
        r.subtitles = c.subtitles
        r.subtitleLanguages = c.subtitleLanguages.joined(separator: ",")
        r.autoSubtitles = c.autoSubtitles
        r.sectionStart = c.sectionStart
        r.sectionEnd = c.sectionEnd
        r.sponsorBlock = c.sponsorBlock
        r.embedExtras = c.embedExtras
        r.cookiesBrowser = cookiesBrowser
        r.speedLimit = speedLimit
        r.proxy = proxy
        r.noPlaylist = noPlaylist ?? Links.wantsSingleVideo(url)
        return r
    }

    func request(url: String, preset: String, noPlaylist: Bool? = nil) -> DownloadRequest {
        var c = defaultChoices()
        c.preset = preset
        return request(url: url, choices: c, noPlaylist: noPlaylist)
    }

    /// Asks yt-dlp about a link.
    func fetchInfo(_ url: String) async throws -> VideoInfo {
        guard engine.isReady else { throw EngineError.message(t("error.engineMissing")) }
        let args = builder.info(url: url, deno: engine.denoPath, noPlaylist: Links.wantsSingleVideo(url),
                                cookiesBrowser: cookiesBrowser, proxy: proxy)
        let runner = ProcessRunner()
        infoRunner = runner
        defer { if infoRunner === runner { infoRunner = nil } }
        let r = try await runner.runToEnd(engine.ytdlp, args)
        // Stopped because a newer link came in: no error to show.
        if runner.cancelled { throw CancellationError() }
        guard r.status == 0, let data = r.output.data(using: .utf8), !data.isEmpty else {
            throw EngineError.message(friendlyError(r.error))
        }
        return try VideoInfo.parse(data)
    }

    private var infoRunner: ProcessRunner?

    /// Stops the video info lookup that's running, if any.
    func cancelFetch() {
        infoRunner?.cancel()
        infoRunner = nil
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

    /// "Clip.mp4 was saved on 16 December 2026 in the same quality. …"
    func savedText(_ entry: HistoryEntry) -> String {
        t("duplicate.text", ["file": (entry.path as NSString).lastPathComponent,
                             "date": entry.date.formatted(Date.FormatStyle(date: .long, time: .omitted, locale: Locale(identifier: language == "ta" ? "ta" : Locale.current.identifier)))])
    }

    func open(_ path: String) { NSWorkspace.shared.open(URL(fileURLWithPath: path)) }
    func reveal(_ path: String) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }
}
