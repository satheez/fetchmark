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

        // Parts of videos and some sites are fetched by ffmpeg itself, so it has to open https links.
        if let r = try? await ProcessRunner.run(engine.folder.appendingPathComponent("ffmpeg"), ["-hide_banner", "-protocols"]) {
            let https = r.output.components(separatedBy: "\n").contains { $0.trimmingCharacters(in: .whitespaces) == "https" }
            note((https ? "✓" : "✗") + " ffmpeg https support")
            if !https { return 1 }
        }
        if let v = try? await ProcessRunner.run(engine.folder.appendingPathComponent("ffmpeg"), ["-hide_banner", "-version"]) {
            let flags = v.output.components(separatedBy: " ").filter { $0.contains("tls") || $0.contains("ssl") || $0.contains("securetransport") }
            note("  ffmpeg TLS: " + flags.joined(separator: " "))
        }
        // ffmpeg opens https itself for parts of videos. Check it can, without and with the system certificates.
        let sample = "https://www.w3schools.com/html/mov_bbb.mp4"
        for withCertificates in [false, true] {
            if withCertificates { unsetenv("FETCHMARK_NO_CERT_FILE") } else { setenv("FETCHMARK_NO_CERT_FILE", "1", 1) }
            let p = try? await ProcessRunner.run(engine.folder.appendingPathComponent("ffprobe"),
                                                 ["-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", sample])
            let mark = p?.status == 0 ? "✓" : "!"
            let said = String(((p?.output ?? "") + (p?.error ?? "")).trimmingCharacters(in: .whitespacesAndNewlines).prefix(300))
            note("\(mark) ffprobe over https \(withCertificates ? "with" : "without") the system certificates: \(said)")
        }
        unsetenv("FETCHMARK_NO_CERT_FILE")

        // YouTube often blocks data-centre computers, so these steps report but don't fail the test,
        // unless FETCHMARK_SELFTEST_STRICT=1.
        let strict = ProcessInfo.processInfo.environment["FETCHMARK_SELFTEST_STRICT"] == "1"
        let builder = ArgumentBuilder(presets: files.presets, progress: files.progress)
        let parser = ProgressParser(spec: files.progress)
        let classifier = ErrorClassifier(rules: files.errors)
        // A YouTube video as M4A with its cover and details, and a 10-second part of an Internet Archive film
        // as 360p MKV, so other sites, the part option and the container are checked too.
        var youtube = DownloadRequest(url: "https://www.youtube.com/watch?v=jNQXAC9IVRw", presetID: "audio-m4a",
                                      folder: folder.appendingPathComponent("downloads").path, template: files.progress.defaultTemplate)
        youtube.embedExtras = true
        var archive = DownloadRequest(url: "https://archive.org/details/BigBuckBunny_124", presetID: "video-360",
                                      folder: youtube.folder, template: "%(title).60s [%(id)s].%(ext)s")
        archive.container = "mkv"
        archive.sectionStart = "0:20"
        archive.sectionEnd = "0:30"
        archive.embedExtras = true
        var failed = false
        for request in [youtube, archive] {
            do {
                let r = try await ProcessRunner.run(engine.ytdlp, builder.info(url: request.url, deno: engine.denoPath, noPlaylist: true))
                guard r.status == 0, let info = try? VideoInfo.parse(Data(r.output.utf8)) else {
                    note("! info failed for \(request.url) (\(classifier.classify(r.error).kind)): \(ErrorClassifier.detail(from: r.error))")
                    failed = true
                    continue
                }
                note("✓ info: \(info.title), \(Formatting.duration(info.duration)), by \(info.channel ?? "?"), best \(info.maxHeight.map { "\($0)p" } ?? "?")")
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
                    let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int) ?? 0
                    note("✓ downloaded \(URL(fileURLWithPath: path).lastPathComponent), \(size / 1024) KB, \(updates) progress lines")
                } else {
                    note("! download failed for \(request.url) (\(classifier.classify(d.error).kind)): \(ErrorClassifier.detail(from: d.error))")
                    note(d.error.components(separatedBy: "\n").suffix(25).joined(separator: "\n"))
                    failed = true
                }
            } catch {
                note("! \(error.localizedDescription)")
                failed = true
            }
        }
        return failed && strict ? 1 : 0

    }
}
