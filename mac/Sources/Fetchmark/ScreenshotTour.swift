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
        let pages: [(Page, String, String, String)] = [
            (.download, "en", "light", "mac-download.png"),
            (.download, "en", "dark", "mac-download-dark.png"),
            (.downloads, "en", "light", "mac-downloads.png"),
            (.history, "en", "light", "mac-history.png"),
            (.settings, "en", "light", "mac-settings.png"),
            (.downloads, "en", "dark", "mac-downloads-dark.png"),
            (.download, "ta", "light", "mac-download-tamil.png"),
        ]
        for (page, lang, theme, name) in pages {
            model.language = lang
            model.theme = theme
            model.page = page
            await capture(window, as: name, in: folder)
        }
        // A real picture and More options open, to check that the picture stays inside the header.
        model.language = "en"
        model.theme = "dark"
        model.page = .download
        model.demoInfo = withPicture
        try? await Task.sleep(for: .seconds(3))
        await capture(window, as: "mac-download-options.png", in: folder)
        // The quality list open: a panel floats over the page, so it is captured from the screen.
        model.demoOpenQuality = true
        await capture(window, as: "mac-quality-list.png", in: folder, withPopovers: true)
        model.demoOpenQuality = false
        model.theme = "system"
        note("Done", folder)
        NSApp.terminate(nil)
    }

    /// Like Big Buck Bunny on YouTube: no 1440p, so the list skips it.
    static let demoQualities = [QualityLevel(height: 2160, fps: 60), QualityLevel(height: 1080, fps: 60),
                                QualityLevel(height: 720, fps: 60), QualityLevel(height: 480, fps: 30),
                                QualityLevel(height: 360, fps: 30)]

    static let demoVideo = VideoInfo(
        isPlaylist: false, id: "aqz-KE-bpKQ", title: "Big Buck Bunny (open movie, CC BY 3.0)", channel: "Blender Foundation",
        duration: 635, thumbnail: nil, url: "https://www.youtube.com/watch?v=aqz-KE-bpKQ",
        subtitleLanguages: ["de", "en", "fr", "ta"], maxHeight: 2160, entries: [], qualities: demoQualities, audioKbps: 160)

    static let withPicture = VideoInfo(
        isPlaylist: false, id: "aqz-KE-bpKQ", title: "Big Buck Bunny (open movie, CC BY 3.0)", channel: "Blender Foundation",
        duration: 635, thumbnail: "https://i.ytimg.com/vi/aqz-KE-bpKQ/maxresdefault.jpg", url: "https://www.youtube.com/watch?v=aqz-KE-bpKQ",
        subtitleLanguages: ["de", "en", "fr", "ta"], maxHeight: 2160, entries: [], qualities: demoQualities, audioKbps: 160)

    private static func addSamples(_ model: AppModel) {
        let samples: [(String, String, DownloadItem.State, Double?, String)] = [
            ("Introduction to linear algebra · Lecture 1", "video-1080", .downloading, 0.62, "4.2 MB/s · 0:41 left"),
            ("Morning walk in Kandy (my own video)", "video-best", .processing, nil, ""),
            ("Tamil grammar lesson 3", "audio-m4a", .done, 1, ""),
            ("Creative Commons nature film", "video-720", .queued, nil, ""),
        ]
        for (title, preset, state, fraction, detail) in samples {
            let request = model.request(url: "https://www.youtube.com/watch?v=sample", preset: preset)
            let item = DownloadItem(request: request, title: title, thumbnail: nil, preset: model.shared.presets.preset(id: preset),
                                    duration: [3125, 412, 1830, 948][model.queue.items.count % 4])
            item.size = [412_000_000, 96_500_000, 28_700_000, nil][model.queue.items.count % 4]
            item.state = state
            item.fraction = fraction
            item.detail = detail
            if state == .done { item.filePath = model.saveFolder + "/" + title + ".m4a" }
            model.queue.addDemo(item)
        }
        let now = Date()
        for (i, (title, preset)) in [("Tamil grammar lesson 3", "audio-m4a"), ("Physics lab demo", "video-720"),
                                     ("My talk at the meetup", "video-best"), ("Lecture notes podcast", "audio-mp3")].enumerated() {
            model.addToHistory(HistoryEntry(title: title, url: "https://www.youtube.com/watch?v=sample\(i)", format: preset,
                                            path: "", date: now.addingTimeInterval(Double(-i) * 86_400), status: "done"))
        }
    }

    private static func capture(_ window: NSWindow, as name: String, in folder: URL, withPopovers: Bool = false) async {
        window.displayIfNeeded()
        try? await Task.sleep(for: .milliseconds(1500))
        let file = folder.appendingPathComponent(name)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        if withPopovers, let screen = NSScreen.screens.first {
            // screencapture counts from the top of the screen; AppKit from the bottom.
            let f = window.frame
            let top = screen.frame.maxY - f.maxY
            process.arguments = ["-x", "-R\(Int(f.minX)),\(Int(top)),\(Int(f.width)),\(Int(f.height))", file.path]
        } else {
            process.arguments = ["-x", "-o", "-l\(window.windowNumber)", file.path]
        }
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
