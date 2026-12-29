import FetchmarkCore
import Foundation

/// One download in the queue.
@MainActor
final class DownloadItem: ObservableObject, Identifiable {
    enum State: Equatable {
        case queued, starting, downloading, processing, paused, done, failed, cancelled
        /// The folder already had a file with this name, so nothing was downloaded. The user picks what to do.
        case exists
    }

    let id = UUID()
    /// The choices made for this download. The sign-in, proxy and speed limit are added when it starts.
    var request: DownloadRequest
    let title: String
    let thumbnail: String?
    let preset: Preset
    /// The video's length, when the site said.
    let duration: Double?
    /// The tallest quality the site had, when it was known.
    let best: Int?
    /// The same for every link to this video.
    let videoKey: String

    @Published var state: State = .queued
    @Published var fraction: Double?
    @Published var detail = ""
    @Published var error: String?
    @Published var errorKind: String?
    @Published var filePath: String?
    /// The file's size: while downloading, what yt-dlp expects; once done, the real file.
    @Published var size: Double?
    /// The bytes it has so far.
    @Published var downloaded: Double?

    var finishedParts = 0
    var finishedBytes: Double = 0
    var runner: ProcessRunner?
    /// True once some of it has been downloaded, so there is something to carry on from.
    var started = false
    /// Fetchmark or the computer stopped before it finished.
    var closed = false
    /// The file yt-dlp said was already there.
    var alreadyThere: String?
    /// The file this one takes the place of once it's complete, when the user chose Replace.
    var replaces: String?

    init(request: DownloadRequest, title: String, thumbnail: String?, preset: Preset, duration: Double? = nil, best: Int? = nil) {
        self.request = request
        self.title = title
        self.thumbnail = thumbnail
        self.preset = preset
        self.duration = duration
        self.best = best
        videoKey = Links.videoKey(request.url)
    }

    /// A part of a video comes down as one file; a whole video as video and audio.
    var expectedParts: Int {
        if case .range = ArgumentBuilder.section(start: request.sectionStart, end: request.sectionEnd) { return 1 }
        return preset.expectedParts
    }

    /// What it saves, to tell when the same thing is asked for again.
    var version: Version {
        Version(preset: preset, best: best, container: request.container, start: request.sectionStart, end: request.sectionEnd)
    }

    var isFinished: Bool { [.done, .failed, .cancelled, .exists].contains(state) }
    var isActive: Bool { [.starting, .downloading, .processing].contains(state) }
    /// Kept between launches: everything that still has something to do.
    var isUnfinished: Bool { isActive || [.queued, .paused, .failed].contains(state) }
    /// Joining and converting can't be paused, and a part of a video would start again from the beginning.
    var canPause: Bool { state == .queued || ([.starting, .downloading].contains(state) && request.canResume) }
    var canResume: Bool { [.paused, .failed, .cancelled].contains(state) }
    /// "Resume" when it carries on from where it stopped, "Retry" when it starts again.
    var carriesOn: Bool { state == .paused || (started && request.canResume) }
    /// Stopped by something other than the user, with nothing lost: the connection dropped, or Fetchmark closed.
    var isInterrupted: Bool { (state == .paused && closed) || (state == .failed && errorKind == "network" && carriesOn) }
}

/// Runs up to three downloads at once; the rest wait their turn.
@MainActor
final class DownloadQueue: ObservableObject {
    @Published private(set) var items: [DownloadItem] = []
    weak var model: AppModel?
    let maxParallel = 3
    private let store: QueueStore?
    private var lastSave = Date.distantPast
    private var willSave = false

    /// Without a store (the README pictures), nothing is kept between launches.
    init(store: QueueStore? = nil) { self.store = store }

    /// What to do about a file that is already there.
    enum Copy {
        case replace(String)
        case keepBoth(String)
    }

    /// The same video in the same quality, somewhere already.
    enum Duplicate {
        case inQueue(DownloadItem)
        case saved(HistoryEntry)
    }

    func add(_ request: DownloadRequest, title: String, thumbnail: String?, duration: Double? = nil, best: Int? = nil, copy: Copy? = nil) {
        guard let model else { return }
        let item = DownloadItem(request: request, title: title, thumbnail: thumbnail,
                                preset: model.shared.presets.preset(id: request.presetID), duration: duration, best: best)
        switch copy {
        case .replace(let path): replace(path, with: item)
        case .keepBoth(let path): item.request.suffix = FileNames.freeSuffix(besides: path, tag: "")
        case nil: keepApart(item)
        }
        items.insert(item, at: 0)
        changed()
    }

    /// Shows an item without running it (used for the README pictures).
    func addDemo(_ item: DownloadItem) { items.append(item) }

    // MARK: Duplicates

    /// The same video in the same quality, unfinished in the list or finished and still in its folder.
    /// `saved` is the history by video; pass it when checking many videos at once.
    func duplicate(of request: DownloadRequest, best: Int?, saved: [String: [HistoryEntry]]? = nil) -> Duplicate? {
        guard let model else { return nil }
        let preset = model.shared.presets.preset(id: request.presetID)
        let version = Version(preset: preset, best: best, container: request.container, start: request.sectionStart, end: request.sectionEnd)
        let key = Links.videoKey(request.url)
        if let item = items.first(where: {
            $0.videoKey == key && $0.isUnfinished && $0.version.isSame(as: version, preset: $0.preset.id, otherPreset: preset.id)
        }) { return .inQueue(item) }
        let rows = (saved ?? model.history?.finishedByVideo() ?? [:])[key] ?? []
        return rows.first {
            $0.savedVersion(model.shared.presets).isSame(as: version, preset: $0.format, otherPreset: preset.id)
                && FileManager.default.fileExists(atPath: $0.path)
        }.map { .saved($0) }
    }

    /// Two qualities of one video would write to the same file name, so the second gets its quality in the name.
    private func keepApart(_ item: DownloadItem) {
        let others = items.filter { $0.videoKey == item.videoKey && $0.isUnfinished && $0.preset.isAudio == item.preset.isAudio }
        guard !others.isEmpty else { return }
        item.request.suffix = FileNames.freeSuffix(names: others.map { "x\($0.request.suffix).x" }, stem: "x", tag: item.version.tag(for: item.preset))
    }

    /// The new file gets a name of its own and takes the old one's place when it's complete.
    private func replace(_ path: String, with item: DownloadItem) {
        item.replaces = path
        item.request.suffix = FileNames.freeSuffix(besides: path, tag: "")
    }

    /// Replace, for a download that found a file with its name.
    func replaceExisting(_ item: DownloadItem) {
        guard item.state == .exists, let path = item.filePath else { return }
        replace(path, with: item)
        startAgain(item)
    }

    /// Keep both, for a download that found a file with its name.
    func keepBoth(_ item: DownloadItem) {
        guard item.state == .exists, let path = item.filePath else { return }
        item.request.suffix = FileNames.freeSuffix(besides: path, tag: "")
        startAgain(item)
    }

    // MARK: Pause, resume, cancel

    /// Stops a download and keeps what it has so far.
    func pause(_ item: DownloadItem) {
        guard item.canPause else { return }
        stop(item, as: .paused)
        changed()
    }

    /// Carries on where a paused, failed or cancelled download stopped. yt-dlp finds the part files by their names.
    func resume(_ item: DownloadItem) {
        guard item.canResume else { return }
        startAgain(item)
    }

    var canPauseAny: Bool { items.contains(where: \.canPause) }
    var canResumeAny: Bool { items.contains(where: resumesWithAll) }

    /// Paused ones, and those the network stopped. Others failed for a reason that trying again won't change.
    private func resumesWithAll(_ item: DownloadItem) -> Bool {
        item.state == .paused || (item.state == .failed && item.errorKind == "network")
    }

    func pauseAll() {
        for item in items where item.canPause { stop(item, as: .paused) }
        changed()
    }

    func resumeAll() {
        for item in items where resumesWithAll(item) { prepare(item) }
        changed()
    }

    func cancel(_ item: DownloadItem) {
        guard item.isActive || item.state == .queued || item.state == .paused else { return }
        stop(item, as: .cancelled)
        changed()
    }

    /// Takes an item off the list, stopping it first if it's running. A downloaded file stays where it is.
    func remove(_ item: DownloadItem) {
        cancel(item)
        items.removeAll { $0.id == item.id }
        changed()
    }

    func clearFinished() {
        items.removeAll { $0.isFinished }
        changed()
    }

    var activeCount: Int { items.filter(\.isActive).count }
    /// Everything that is running, waiting, or can be carried on.
    var openCount: Int { items.filter { $0.isActive || $0.state == .queued || $0.state == .paused || $0.isInterrupted }.count }
    var pausedCount: Int { items.filter { $0.state == .paused }.count }

    /// The new state shows at once; the program itself may take a moment to stop.
    private func stop(_ item: DownloadItem, as state: DownloadItem.State) {
        item.state = state
        item.detail = ""
        item.runner?.cancel()
    }

    private func startAgain(_ item: DownloadItem) {
        prepare(item)
        changed()
    }

    /// Back to waiting. How far it got stays on show until yt-dlp reports where it carries on.
    private func prepare(_ item: DownloadItem) {
        item.state = .queued
        item.detail = ""
        item.error = nil
        item.errorKind = nil
        item.filePath = nil
        item.alreadyThere = nil
        item.finishedParts = 0
        item.finishedBytes = 0
        item.closed = false
        if !item.started || !item.request.canResume { item.fraction = nil; item.downloaded = nil }
    }

    // MARK: Between launches

    /// Puts back the downloads that weren't finished last time, paused.
    func restore() {
        guard let model, let store else { return }
        items = store.load().map { saved in
            let item = DownloadItem(request: saved.request, title: saved.title, thumbnail: saved.thumbnail,
                                    preset: model.shared.presets.preset(id: saved.request.presetID), duration: saved.duration, best: saved.best)
            item.fraction = saved.fraction
            item.size = saved.size
            item.downloaded = saved.downloaded
            item.started = saved.started
            item.replaces = saved.replaces
            item.error = saved.error
            item.errorKind = saved.errorKind
            item.state = saved.error == nil ? .paused : .failed
            if item.state == .paused && item.started { item.closed = true; item.detail = model.t("downloads.interrupted") }
            return item
        }
    }

    /// Fetchmark is closing: note how far each download got, and stop them.
    func shutDown() {
        save()
        for item in items { item.runner?.cancel() }
    }

    /// Once, a moment after the last of several changes, so adding a long playlist writes the list once.
    private func saveSoon() {
        guard store != nil, !willSave else { return }
        willSave = true
        Task {
            try? await Task.sleep(for: .milliseconds(200))
            if willSave { save() }
        }
    }

    private func save() {
        willSave = false
        lastSave = Date()
        store?.save(items.filter(\.isUnfinished).map {
            SavedDownload(request: $0.request, title: $0.title, thumbnail: $0.thumbnail, duration: $0.duration, best: $0.best,
                          fraction: $0.fraction, size: $0.size, downloaded: $0.downloaded, started: $0.started, replaces: $0.replaces,
                          error: $0.state == .failed ? $0.error : nil, errorKind: $0.state == .failed ? $0.errorKind : nil)
        })
    }

    // MARK: Running

    /// After any change: start what can start, and keep the list on disk up to date.
    private func changed() {
        // A download that was paused and resumed at once waits for its old program to end.
        while activeCount < maxParallel, let next = items.last(where: { $0.state == .queued && $0.runner == nil }) {
            start(next)
        }
        saveSoon()
    }

    private func start(_ item: DownloadItem) {
        guard let model else { return }
        let engine = model.engine
        guard engine.isReady else {
            fail(item, message: model.t("error.engineMissing"), kind: "engineMissing")
            return
        }
        item.state = .starting
        item.detail = ""
        Paths.ensure(URL(fileURLWithPath: item.request.folder))
        // From Settings as they are now, so choosing a browser there and pressing Retry works.
        var request = item.request
        request.cookiesBrowser = model.cookiesBrowser
        request.speedLimit = model.speedLimit
        request.proxy = model.proxy
        let args = model.builder.download(request, ffmpeg: engine.folder.path, deno: engine.denoPath)
        let runner = ProcessRunner()
        item.runner = runner
        runner.onLine = { [weak self, weak item, weak runner] line in
            guard let self, let item, let runner, !runner.cancelled else { return }
            self.handle(line, for: item)
        }
        runner.onExit = { [weak self, weak item, weak runner] status, stderr in
            guard let self, let item, let runner else { return }
            self.finish(item, runner: runner, status: status, stderr: stderr)
        }
        do {
            try runner.start(engine.ytdlp, args)
        } catch {
            item.runner = nil
            fail(item, message: error.localizedDescription, kind: "unknown")
        }
    }

    private func handle(_ line: String, for item: DownloadItem) {
        guard let model, let event = model.parser.parse(line) else { return }
        switch event {
        case .progress(let p):
            // yt-dlp also says "finished", with no byte count, for a file that was already there.
            if p.downloaded != nil { item.started = true }
            if p.status == "finished" {
                item.finishedParts += 1
                item.finishedBytes += p.total ?? p.downloaded ?? 0
                if item.finishedBytes > 0 { item.size = item.finishedBytes; item.downloaded = item.finishedBytes }
                item.fraction = ProgressParser.overall(finishedParts: item.finishedParts, current: nil, expectedParts: item.expectedParts)
            } else {
                item.state = .downloading
                if let total = p.total { item.size = item.finishedBytes + total }
                if let have = p.downloaded { item.downloaded = item.finishedBytes + have }
                item.fraction = ProgressParser.overall(finishedParts: item.finishedParts, current: p.fraction, expectedParts: item.expectedParts)
                var bits: [String] = []
                let speed = Formatting.speed(p.speed)
                if !speed.isEmpty { bits.append(speed) }
                if let eta = p.eta { bits.append(model.t("downloads.timeLeft", ["time": Formatting.duration(eta)])) }
                item.detail = bits.joined(separator: " · ")
                if Date().timeIntervalSince(lastSave) > 5 { saveSoon() }
            }
        case .processing:
            item.state = .processing
            item.detail = ""
        case .exists(let path):
            item.alreadyThere = path
        case .done(let path):
            item.filePath = path
        }
    }

    private func finish(_ item: DownloadItem, runner: ProcessRunner, status: Int32, stderr: String) {
        guard item.runner === runner else { return }
        item.runner = nil
        defer { changed() }
        guard let model, !runner.cancelled else { return }   // paused, cancelled or removed: its state is already set
        guard status == 0 else {
            fail(item, message: model.friendlyError(stderr), kind: model.errorKind(stderr))
            return
        }
        if let path = item.filePath, path == item.alreadyThere, !item.started {
            foundExisting(item, path)
            return
        }
        if let old = item.replaces, let new = item.filePath {
            // If the old file can't be moved aside, the new one stays under its own name.
            if let path = try? FileNames.replace(old, with: new) { item.filePath = path }
            item.replaces = nil
        }
        item.state = .done
        item.fraction = 1
        item.detail = ""
        if let path = item.filePath,
           let bytes = (try? FileManager.default.attributesOfItem(atPath: path))?[.size] as? NSNumber {
            item.size = bytes.doubleValue
        }
        model.addToHistory(HistoryEntry(title: item.title, url: item.request.url, format: item.preset.id,
                                        path: item.filePath ?? item.request.folder, date: Date(), status: "done", version: item.version.text))
    }

    /// yt-dlp downloads nothing when the folder has a file with the same name. If that file is known to be something else
    /// (another quality, or another video with the same title), this one is saved beside it; otherwise the user decides.
    private func foundExisting(_ item: DownloadItem, _ path: String) {
        if let model, item.request.suffix.isEmpty, let prior = model.history?.finished(at: path) {
            let sameVideo = Links.videoKey(prior.url) == item.videoKey
            let sameVersion = prior.savedVersion(model.shared.presets).isSame(as: item.version, preset: prior.format, otherPreset: item.preset.id)
            if !(sameVideo && sameVersion) {
                item.request.suffix = FileNames.freeSuffix(besides: path, tag: sameVideo ? item.version.tag(for: item.preset) : "")
                prepare(item)
                return
            }
        }
        item.state = .exists
        item.fraction = nil
        item.detail = ""
    }

    private func fail(_ item: DownloadItem, message: String, kind: String) {
        item.state = .failed
        item.error = message
        item.errorKind = kind
        item.detail = ""
        guard kind != "engineMissing" else { return }
        model?.addToHistory(HistoryEntry(title: item.title, url: item.request.url, format: item.preset.id,
                                         path: "", date: Date(), status: "failed"))
    }
}
