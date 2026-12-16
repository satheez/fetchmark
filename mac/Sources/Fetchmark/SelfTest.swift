import FetchmarkCore
import Foundation

/// `Fetchmark --self-test <folder>`: sets up the engine in a fresh folder, checks each part runs,
/// then (if YouTube lets this computer in) reads a short public video's info and downloads its audio.
/// Writes self-test.log into the folder. Exits 0 when the engine is set up and works.
@MainActor
enum SelfTest {
    static var log = ""
    static var folder = URL(fileURLWithPath: NSTemporaryDirectory())

    static func start(folder: URL) {
        self.folder = folder
        Task { @MainActor in exit(await run()) }
    }

    static func note(_ s: String) {
        print(s)
        log += s + "\n"
        try? log.write(to: folder.appendingPathComponent("self-test.log"), atomically: true, encoding: .utf8)
    }

    static func run() async -> Int32 {
        Paths.ensure(folder)
        guard let dir = SharedFiles.locate(), let files = try? SharedFiles.load(from: dir) else {
            note("✗ shared files not found"); return 1
        }
        note("Shared files: \(dir.path)")
        let strings = Strings(table: files.strings, language: "en")
        let engine = EngineManager(spec: files.engine, folder: folder.appendingPathComponent("engine"), strings: { strings })
        await engine.install()
        guard engine.isReady else {
            if case .failed(let m) = engine.status { note("✗ " + m) } else { note("✗ engine not ready") }
            return 1
        }
        note("✓ engine installed in \(engine.folder.path)")

        var ok = true
        for (name, args) in [("yt-dlp", ["--version"]), ("ffmpeg", ["-hide_banner", "-version"]), ("ffprobe", ["-hide_banner", "-version"]), ("deno", ["--version"])] {
            let exe = engine.folder.appendingPathComponent(name)
            guard FileManager.default.isExecutableFile(atPath: exe.path) else { note("✗ \(name) missing"); ok = false; continue }
            do {
                let r = try await ProcessRunner.run(exe, args)
                note((r.status == 0 ? "✓ " : "✗ ") + "\(name): " + (r.output.components(separatedBy: "\n").first ?? ""))
                if r.status != 0 { ok = false; note(r.error) }
            } catch {
                note("✗ \(name) didn't start: \(error.localizedDescription)"); ok = false
            }
        }
        guard ok else { return 1 }

        // YouTube often blocks data-centre computers, so these steps report but don't fail the test,
        // unless FETCHMARK_SELFTEST_STRICT=1.
        let strict = ProcessInfo.processInfo.environment["FETCHMARK_SELFTEST_STRICT"] == "1"
        let url = "https://www.youtube.com/watch?v=jNQXAC9IVRw"
        let builder = ArgumentBuilder(presets: files.presets, progress: files.progress)
        let parser = ProgressParser(spec: files.progress)
        let classifier = ErrorClassifier(rules: files.errors)
        do {
            let r = try await ProcessRunner.run(engine.ytdlp, builder.info(url: url, deno: engine.denoPath, noPlaylist: true))
            if r.status == 0, let info = try? VideoInfo.parse(Data(r.output.utf8)) {
                note("✓ info: \(info.title), \(Formatting.duration(info.duration)), by \(info.channel ?? "?")")
            } else {
                note("! info failed (\(classifier.classify(r.error).kind)): \(ErrorClassifier.detail(from: r.error))")
                return strict ? 1 : 0
            }
            let out = folder.appendingPathComponent("downloads")
            let request = DownloadRequest(url: url, presetID: "audio-m4a", folder: out.path, template: files.progress.defaultTemplate,
                                          subtitles: "off", subtitleLanguage: "en", noPlaylist: true)
            let d = try await ProcessRunner.run(engine.ytdlp, builder.download(request, ffmpeg: engine.folder.path, deno: engine.denoPath))
            var path: String?
            var updates = 0
            for line in d.output.components(separatedBy: "\n") {
                switch parser.parse(line) {
                case .done(let p): path = p
                case .progress: updates += 1
                default: break
                }
            }
            if d.status == 0, let path, FileManager.default.fileExists(atPath: path) {
                note("✓ downloaded \(URL(fileURLWithPath: path).lastPathComponent) with \(updates) progress lines")
            } else {
                note("! download failed (\(classifier.classify(d.error).kind)): \(ErrorClassifier.detail(from: d.error))")
                return strict ? 1 : 0
            }
        } catch {
            note("! \(error.localizedDescription)")
            return strict ? 1 : 0
        }
        return 0
    }
}
