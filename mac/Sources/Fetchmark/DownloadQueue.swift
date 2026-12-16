import FetchmarkCore
import Foundation

/// One download in the queue.
@MainActor
final class DownloadItem: ObservableObject, Identifiable {
    enum State: Equatable { case queued, starting, downloading, processing, done, failed, cancelled }

    let id = UUID()
    let request: DownloadRequest
    let title: String
    let thumbnail: String?
    let preset: Preset
    /// The video's length, when the site said.
    let duration: Double?

    @Published var state: State = .queued
    @Published var fraction: Double?
    @Published var detail = ""
    @Published var error: String?
    @Published var errorKind: String?
    @Published var filePath: String?
    /// The file's size: while downloading, what yt-dlp expects; once done, the real file.
    @Published var size: Double?

    var finishedParts = 0
    var finishedBytes: Double = 0
    var runner: ProcessRunner?

    init(request: DownloadRequest, title: String, thumbnail: String?, preset: Preset, duration: Double? = nil) {
        self.request = request
        self.title = title
        self.thumbnail = thumbnail
        self.preset = preset
        self.duration = duration
    }

    /// A part of a video comes down as one file; a whole video as video and audio.
    var expectedParts: Int {
        if case .range = ArgumentBuilder.section(start: request.sectionStart, end: request.sectionEnd) { return 1 }
        return preset.expectedParts
    }

    var isFinished: Bool { [.done, .failed, .cancelled].contains(state) }
    var isActive: Bool { [.starting, .downloading, .processing].contains(state) }
}

/// Runs up to three downloads at once; the rest wait their turn.
@MainActor
final class DownloadQueue: ObservableObject {
    @Published private(set) var items: [DownloadItem] = []
    weak var model: AppModel?
    let maxParallel = 3

    func add(_ request: DownloadRequest, title: String, thumbnail: String?, duration: Double? = nil) {
        guard let model else { return }
        let item = DownloadItem(request: request, title: title, thumbnail: thumbnail,
                                preset: model.shared.presets.preset(id: request.presetID), duration: duration)
        items.insert(item, at: 0)
        pump()
    }

    /// Shows an item without running it (used for the README pictures).
    func addDemo(_ item: DownloadItem) { items.append(item) }

    func cancel(_ item: DownloadItem) {
        switch item.state {
        case .queued:
            item.state = .cancelled
        case .starting, .downloading, .processing:
            item.runner?.cancel()
        default:
            break
        }
    }

    /// Takes an item off the list, stopping it first if it's running. A downloaded file stays where it is.
    func remove(_ item: DownloadItem) {
        if item.isActive || item.state == .queued { cancel(item) }
        items.removeAll { $0.id == item.id }
        pump()
    }

    func retry(_ item: DownloadItem) {
        guard item.isFinished else { return }
        item.state = .queued
        item.fraction = nil
        item.detail = ""
        item.error = nil
        item.errorKind = nil
        item.filePath = nil
        item.size = nil
        item.finishedParts = 0
        item.finishedBytes = 0
        pump()
    }

    func clearFinished() { items.removeAll { $0.isFinished } }

    var activeCount: Int { items.filter(\.isActive).count }

    private func pump() {
        while activeCount < maxParallel, let next = items.last(where: { $0.state == .queued }) {
            start(next)
        }
    }

    private func start(_ item: DownloadItem) {
        guard let model else { return }
        let engine = model.engine
        guard engine.isReady else {
            fail(item, message: model.t("error.engineMissing"), kind: "engineMissing")
            return
        }
        item.state = .starting
        Paths.ensure(URL(fileURLWithPath: item.request.folder))
        let args = model.builder.download(item.request, ffmpeg: engine.folder.path, deno: engine.denoPath)
        let runner = ProcessRunner()
        item.runner = runner
        runner.onLine = { [weak self, weak item] line in
            guard let self, let item else { return }
            self.handle(line, for: item)
        }
        runner.onExit = { [weak self, weak item] status, stderr in
            guard let self, let item else { return }
            self.finish(item, status: status, stderr: stderr, cancelled: runner.cancelled)
        }
        do {
            try runner.start(engine.ytdlp, args)
        } catch {
            fail(item, message: error.localizedDescription, kind: "unknown")
        }
    }

    private func handle(_ line: String, for item: DownloadItem) {
        guard let model, let event = model.parser.parse(line) else { return }
        switch event {
        case .progress(let p):
            if p.status == "finished" {
                item.finishedParts += 1
                item.finishedBytes += p.total ?? p.downloaded ?? 0
                item.size = item.finishedBytes > 0 ? item.finishedBytes : item.size
                item.fraction = ProgressParser.overall(finishedParts: item.finishedParts, current: nil, expectedParts: item.expectedParts)
            } else {
                item.state = .downloading
                if let total = p.total { item.size = item.finishedBytes + total }
                item.fraction = ProgressParser.overall(finishedParts: item.finishedParts, current: p.fraction, expectedParts: item.expectedParts)
                var bits: [String] = []
                let speed = Formatting.speed(p.speed)
                if !speed.isEmpty { bits.append(speed) }
                if let eta = p.eta { bits.append(model.t("downloads.timeLeft", ["time": Formatting.duration(eta)])) }
                item.detail = bits.joined(separator: " · ")
            }
        case .processing:
            item.state = .processing
            item.detail = ""
        case .done(let path):
            item.filePath = path
        }
    }

    private func finish(_ item: DownloadItem, status: Int32, stderr: String, cancelled: Bool) {
        item.runner = nil
        defer { pump() }
        guard let model else { return }
        if cancelled {
            item.state = .cancelled
            item.detail = ""
            return
        }
        if status == 0 {
            item.state = .done
            item.fraction = 1
            item.detail = ""
            if let path = item.filePath,
               let bytes = (try? FileManager.default.attributesOfItem(atPath: path))?[.size] as? NSNumber {
                item.size = bytes.doubleValue
            }
            model.addToHistory(HistoryEntry(title: item.title, url: item.request.url, format: item.preset.id,
                                            path: item.filePath ?? item.request.folder, date: Date(), status: "done"))
        } else {
            fail(item, message: model.friendlyError(stderr), kind: model.errorKind(stderr))
        }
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
