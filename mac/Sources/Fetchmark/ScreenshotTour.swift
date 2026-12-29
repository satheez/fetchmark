import AppKit
import FetchmarkCore
import SwiftUI

/// `FETCHMARK_SCREENSHOTS=<folder>`: shows each page with sample content, saves a PNG of the window
/// with `screencapture`, then quits. The GitHub build runs this to make the README pictures.
/// Run it with FETCHMARK_HOME set to an empty folder so it doesn't touch real settings or history.
@MainActor
enum ScreenshotTour {
    static var folder: URL? {
        guard let path = ProcessInfo.processInfo.environment["FETCHMARK_SCREENSHOTS"], !path.isEmpty else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    private static var log = ""

    static func run(into folder: URL) async {
        Paths.ensure(folder)
        let model = AppModel.shared
        model.acceptedNotice = true
        model.language = "en"
        model.saveFolder = NSHomeDirectory() + "/Movies/Fetchmark"
        model.engine.status = .ready
        model.engine.ytdlpVersion = model.engine.ytdlpVersion ?? "2026.12.01"
        model.engine.ffmpegInstalled = true
        model.engine.denoInstalled = true
        addSamples(model)

        try? await Task.sleep(for: .seconds(1))
        guard let window = NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain }) else {
            note("No window", folder); NSApp.terminate(nil); return
        }
        window.setContentSize(NSSize(width: 1180, height: 820))
        window.center()
        NSApp.activate(ignoringOtherApps: true)

        model.page = .download
        await capture(window, as: "mac-home.png", in: folder)
        model.demoFetching = true
        await capture(window, as: "mac-fetching.png", in: folder)
        model.demoFetching = false
        model.demoInfo = demoVideo
        try? await Task.sleep(for: .seconds(3))   // the thumbnail comes from the web
        let pages: [(Page, String, String)] = [
            (.download, "en", "mac-download.png"),
            (.downloads, "en", "mac-downloads.png"),
            (.history, "en", "mac-history.png"),
            (.settings, "en", "mac-settings.png"),
            (.download, "ta", "mac-download-tamil.png"),
        ]
        for (page, language, name) in pages {
            model.language = language
            model.page = page
            await capture(window, as: name, in: folder)
        }
        note("Done", folder)
        NSApp.terminate(nil)
    }

    /// Like Big Buck Bunny on YouTube: no 1440p, so the list skips it.
    static let demoQualities = [QualityLevel(height: 2160, fps: 60), QualityLevel(height: 1080, fps: 60),
                                QualityLevel(height: 720, fps: 60), QualityLevel(height: 480, fps: 30),
                                QualityLevel(height: 360, fps: 30)]

    /// With sizes, so the pictures show them.
    static let demoFormats: [SiteFormat] = {
        let video: [(height: Double, fps: Double, bytes: Double)] = [
            (360, 30, 24_000_000), (480, 30, 51_000_000), (720, 60, 122_000_000), (1080, 60, 235_000_000), (2160, 60, 1_190_000_000),
        ]
        // 4K comes as VP9 on YouTube, so "Best for any player" is the 1080p one.
        return video.map { SiteFormat(height: $0.height, fps: $0.fps, vcodec: $0.height > 1080 ? "vp9" : "avc1", acodec: "none", ext: "mp4", bytes: $0.bytes) }
            + [SiteFormat(vcodec: "none", acodec: "opus", ext: "webm", bytes: 10_700_000),
               SiteFormat(vcodec: "none", acodec: "mp4a.40.2", ext: "m4a", bytes: 10_300_000)]
    }()

    static let demoVideo = VideoInfo(
        isPlaylist: false, id: "aqz-KE-bpKQ", title: "Big Buck Bunny (open movie, CC BY 3.0)", channel: "Blender Foundation",
        duration: 635, thumbnail: "https://i.ytimg.com/vi/aqz-KE-bpKQ/maxresdefault.jpg", url: "https://www.youtube.com/watch?v=aqz-KE-bpKQ",
        subtitleLanguages: ["de", "en", "fr", "ta"], maxHeight: 2160, entries: [], qualities: demoQualities, audioKbps: 160,
        formats: demoFormats)

    private static func addSamples(_ model: AppModel) {
        struct Sample {
            let title: String, preset: String, state: DownloadItem.State, length: Double, size: Double
            var fraction: Double?, detail = "", network = false
        }
        let samples = [
            Sample(title: "Introduction to linear algebra, lecture 1", preset: "video-1080", state: .downloading, length: 3125, size: 412_000_000,
                   fraction: 0.62, detail: "4.2 MB/s · " + model.t("downloads.timeLeft", ["time": "0:41"])),
            Sample(title: "A walk through Jaffna market", preset: "video-2160", state: .paused, length: 1265, size: 1_200_000_000, fraction: 0.38),
            Sample(title: "Evening raga, live in Chennai", preset: "audio-m4a", state: .failed, length: 2712, size: 43_400_000, fraction: 0.71, network: true),
            Sample(title: "Creative Commons nature film", preset: "video-720", state: .queued, length: 948, size: 186_000_000),
            Sample(title: "Tamil grammar lesson 3", preset: "audio-m4a", state: .done, length: 1830, size: 28_700_000, fraction: 1),
        ]
        for s in samples {
            let request = model.request(url: "https://www.youtube.com/watch?v=sample", preset: s.preset)
            let item = DownloadItem(request: request, title: s.title, thumbnail: nil, preset: model.shared.presets.preset(id: s.preset), duration: s.length)
            item.size = s.size
            item.state = s.state
            item.fraction = s.fraction
            item.downloaded = s.fraction.map { $0 * s.size }
            item.detail = s.detail
            item.started = s.fraction != nil
            if s.network { item.errorKind = "network"; item.error = model.t("error.network") }
            if s.state == .done { item.filePath = model.saveFolder + "/" + s.title + ".m4a" }
            model.queue.addDemo(item)
        }
        let now = Date()
        for (i, (title, preset)) in [("Tamil grammar lesson 3", "audio-m4a"), ("Physics lab demo", "video-720"),
                                     ("My talk at the meetup", "video-best"), ("Lecture notes podcast", "audio-mp3")].enumerated() {
            model.addToHistory(HistoryEntry(title: title, url: "https://www.youtube.com/watch?v=sample\(i)", format: preset,
                                            path: "", date: now.addingTimeInterval(Double(-i) * 86_400), status: "done"))
        }
    }

    private static func capture(_ window: NSWindow, as name: String, in folder: URL) async {
        window.displayIfNeeded()
        try? await Task.sleep(for: .milliseconds(1500))
        let file = folder.appendingPathComponent(name)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-x", "-o", "-l\(window.windowNumber)", file.path]
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            process.terminationHandler = { _ in done.resume() }
            do { try process.run() } catch { process.terminationHandler = nil; done.resume() }
        }
        note(FileManager.default.fileExists(atPath: file.path) ? "Saved \(name)" : "Could not save \(name)", folder)
    }

    private static func note(_ line: String, _ folder: URL) {
        log += line + "\n"
        try? log.write(to: folder.appendingPathComponent("screenshots.log"), atomically: true, encoding: .utf8)
    }
}
