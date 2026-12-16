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
