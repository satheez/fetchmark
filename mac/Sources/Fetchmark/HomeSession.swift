import AppKit
import FetchmarkCore
import Foundation

/// The Download page's state and its lookups. It belongs to the app, not the page,
/// so a video you looked up is still there after you visit Downloads or Settings.
@MainActor
final class HomeSession: ObservableObject {
    @Published var link = ""
    @Published var info: VideoInfo?
    @Published var infoURL = ""
    @Published var fetching = false
    @Published var message: String?
    @Published var isError = false
    @Published var choices: DownloadChoices?
    /// Set when too many links were looked up in a minute; Paste and Get info wait until then.
    @Published private(set) var pausedUntil: Date?

    /// Set when a video that's already here is asked for again; the page shows it as a question.
    @Published var question: Question?

    /// The video, or videos, waiting for an answer.
    struct Question: Identifiable {
        enum Found {
            /// Already in Downloads, not finished.
            case queued
            /// Saved earlier, and the file is still there.
            case saved(HistoryEntry)
            /// Some videos of a playlist.
            case several(Int)
        }
        struct Wanted {
            let request: DownloadRequest
            let title: String
            let thumbnail: String?
            let duration: Double?
            let best: Int?
            let duplicate: DownloadQueue.Duplicate?
        }
        let id = UUID()
        let found: Found
        let wanted: [Wanted]
    }

    enum Answer { case replace, keepBoth, skip }

    /// More than this many lookups in `window` seconds pauses lookups for `window` seconds.
    static let maxLookups = 60
    static let window: TimeInterval = 60

    private var fetchingURL = ""
    /// Each lookup gets a number; an answer for an older number is dropped without a word.
    private var generation = 0
    private var lookups: [Date] = []
    /// The link last looked up or downloaded, so the clipboard doesn't put it straight back.
    private var lastUsedURL: String?

    private var model: AppModel { AppModel.shared }

    var isPaused: Bool { pausedUntil.map { $0 > Date() } ?? false }

    /// Pastes the clipboard and looks it up. The same link that's already loading or shown is left alone;
    /// any other link stops the lookup that's running and starts a new one.
    func paste() {
        guard let s = NSPasteboard.general.string(forType: .string) else { return }
        let text = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = Links.normalize(text) {
            if fetching && url == fetchingURL { return }
            if !fetching && info != nil && url == infoURL { link = url; return }
        }
        link = text
        fetch()
    }

    func fetch() {
        guard let url = Links.normalize(link) else {
            stopFetch()
            message = model.t("home.invalidUrl")
            isError = true
            info = nil
            return
        }
        if fetching && url == fetchingURL { return }
        guard allowLookup() else { return }
        stopFetch()
        link = url
        fetchingURL = url
        lastUsedURL = url
        fetching = true
        message = nil
        info = nil
        // Other sites' icons wait until yt-dlp has accepted the link.
        if model.icons.isPopular(url) { model.icons.load(for: url, proxy: model.proxy) }
        generation += 1
        let mine = generation
        Task {
            do {
                let result = try await model.fetchInfo(url)
                guard mine == generation else { return }
                var c = model.defaultChoices()
                let available = result.subtitleLanguages
                if !available.isEmpty {
                    let keep = c.subtitleLanguages.filter(available.contains)
                    c.subtitleLanguages = keep.isEmpty ? [available.contains("en") ? "en" : available[0]] : keep
                }
                if !model.shared.presets.preset(id: c.preset).isAvailable(in: result) { c.preset = "video-best" }
                choices = c
                infoURL = url
                info = result
                model.icons.load(for: url, proxy: model.proxy)
            } catch {
                guard mine == generation else { return }
                if !(error is CancellationError) {
                    message = error.localizedDescription
                    isError = true
                }
            }
            if mine == generation { fetching = false }
        }
    }

    /// Stops the running lookup quietly.
    func stopFetch() {
        guard fetching else { return }
        generation += 1
        model.cancelFetch()
        fetching = false
    }

    func clear() {
        stopFetch()
        link = ""
        info = nil
        message = nil
    }

    // MARK: Download, asking first about what's already here

    func download(_ info: VideoInfo, _ choices: DownloadChoices) {
        let request = model.request(url: info.url ?? infoURL, choices: choices, noPlaylist: true)
        let duplicate = model.queue.duplicate(of: request, best: info.bestTier)
        let wanted = Question.Wanted(request: request, title: info.title, thumbnail: info.thumbnail, duration: info.duration,
                                     best: info.bestTier, duplicate: duplicate)
        switch duplicate {
        case nil: add([wanted], .skip)
        case .inQueue: question = Question(found: .queued, wanted: [wanted])
        case .saved(let entry): question = Question(found: .saved(entry), wanted: [wanted])
        }
    }

    func download(_ entries: [PlaylistEntry], _ choices: DownloadChoices) {
        var c = choices
        c.sectionStart = ""
        c.sectionEnd = ""
        let saved = model.history?.finishedByVideo() ?? [:]
        let wanted = entries.map { e in
            let request = model.request(url: e.url, choices: c, noPlaylist: true)
            return Question.Wanted(request: request, title: e.title, thumbnail: nil, duration: e.duration, best: nil,
                                   duplicate: model.queue.duplicate(of: request, best: nil, saved: saved))
        }
        let here = wanted.filter { $0.duplicate != nil }.count
        if here == 0 { add(wanted, .skip) } else { question = Question(found: .several(here), wanted: wanted) }
    }

    func answer(_ question: Question, _ answer: Answer) {
        self.question = nil
        add(question.wanted, answer)
    }

    /// Adds the videos. A video that's still in Downloads is never added twice.
    private func add(_ wanted: [Question.Wanted], _ answer: Answer) {
        for w in wanted {
            var copy: DownloadQueue.Copy?
            switch (w.duplicate, answer) {
            case (nil, _): break
            case (.saved(let entry), .replace): copy = .replace(entry.path)
            case (.saved(let entry), .keepBoth): copy = .keepBoth(entry.path)
            default: continue
            }
            model.queue.add(w.request, title: w.title, thumbnail: w.thumbnail, duration: w.duration, best: w.best, copy: copy)
        }
        done()
    }

    /// After Download: the box empties and the page is ready for the next link.
    func done() {
        lastUsedURL = infoURL.isEmpty ? lastUsedURL : infoURL
        message = model.t("home.added")
        isError = false
        info = nil
        infoURL = ""
        link = ""
        choices = model.defaultChoices()
    }

    /// Fills the empty box with a link from the clipboard, unless it's the one just used.
    func useClipboard() {
        guard link.isEmpty, info == nil, !fetching, let s = NSPasteboard.general.string(forType: .string),
              let url = Links.normalize(s), url != lastUsedURL else { return }
        link = url
        message = model.t("home.clipboardFound")
        isError = false
    }

    private func allowLookup() -> Bool {
        let now = Date()
        if isPaused {
            showPaused()
            return false
        }
        lookups.removeAll { now.timeIntervalSince($0) > Self.window }
        guard lookups.count < Self.maxLookups else {
            pausedUntil = now.addingTimeInterval(Self.window)
            lookups.removeAll()
            showPaused()
            Task {
                try? await Task.sleep(for: .seconds(Self.window))
                pausedUntil = nil
                if message == model.t("home.tooMany") { message = nil }
            }
            return false
        }
        lookups.append(now)
        return true
    }

    private func showPaused() {
        message = model.t("home.tooMany")
        isError = true
    }
}
