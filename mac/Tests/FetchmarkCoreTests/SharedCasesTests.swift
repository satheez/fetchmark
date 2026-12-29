import SQLite3
import XCTest
@testable import FetchmarkCore

/// Runs the cases in shared/tests. The Windows tests run the same files, so both apps behave alike.
final class SharedCasesTests: XCTestCase {
    static let repo = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static let shared = repo.appendingPathComponent("shared")

    var files: SharedFiles!

    override func setUpWithError() throws {
        files = try SharedFiles.load(from: Self.shared)
    }

    func cases(_ name: String) throws -> [String: Any] {
        let data = try Data(contentsOf: Self.shared.appendingPathComponent("tests/\(name)"))
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    func optionalDouble(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue }
    func optionalString(_ v: Any?) -> String? { v as? String }

    func testProgressLines() throws {
        let parser = ProgressParser(spec: files.progress)
        for case let c as [String: Any] in try cases("progress-cases.json")["cases"] as! [Any] {
            let line = c["line"] as! String
            let got = parser.parse(line)
            guard let expect = c["expect"] as? [String: Any] else {
                XCTAssertNil(got, "line \(line.debugDescription) should be ignored")
                continue
            }
            switch expect["type"] as! String {
            case "done":
                XCTAssertEqual(got, .done(path: expect["path"] as! String), line)
            case "exists":
                XCTAssertEqual(got, .exists(path: expect["path"] as! String), line)
            case "processing":
                XCTAssertEqual(got, .processing, line)
            default:
                let want = ProgressUpdate(status: expect["status"] as! String,
                                          downloaded: optionalDouble(expect["downloaded"]),
                                          total: optionalDouble(expect["total"]),
                                          speed: optionalDouble(expect["speed"]),
                                          eta: optionalDouble(expect["eta"]),
                                          fraction: optionalDouble(expect["fraction"]))
                XCTAssertEqual(got, .progress(want), line)
            }
        }
    }

    func testErrors() throws {
        let classifier = ErrorClassifier(rules: files.errors)
        for case let c as [String: Any] in try cases("error-cases.json")["cases"] as! [Any] {
            XCTAssertEqual(classifier.classify(c["text"] as! String).kind, c["kind"] as! String, c["text"] as! String)
        }
    }

    func testLinks() throws {
        for case let c as [String: Any] in try cases("url-cases.json")["cases"] as! [Any] {
            let input = c["input"] as! String
            let got = Links.normalize(input)
            XCTAssertEqual(got, optionalString(c["normalized"]), input.debugDescription)
            if let got, let single = c["noPlaylist"] as? Bool {
                XCTAssertEqual(Links.wantsSingleVideo(got), single, got)
            }
        }
    }

    func testChecksums() throws {
        for case let c as [String: Any] in try cases("checksum-cases.json")["cases"] as! [Any] {
            XCTAssertEqual(Checksums.find(in: c["sums"] as! String, asset: c["asset"] as! String),
                           optionalString(c["expect"]), c["asset"] as! String)
        }
    }

    func testArguments() throws {
        let builder = ArgumentBuilder(presets: files.presets, progress: files.progress)
        let all = try cases("argument-cases.json")
        for case let c as [String: Any] in all["download"] as! [Any] {
            let i = c["input"] as! [String: Any]
            var request = DownloadRequest(url: i["url"] as! String, presetID: i["preset"] as! String,
                                          folder: i["folder"] as! String, template: i["template"] as! String)
            request.container = i["container"] as! String
            request.subtitles = i["subtitles"] as! String
            request.subtitleLanguages = i["subtitleLanguages"] as! String
            request.autoSubtitles = i["autoSubtitles"] as! Bool
            request.sectionStart = i["sectionStart"] as! String
            request.sectionEnd = i["sectionEnd"] as! String
            request.sponsorBlock = i["sponsorBlock"] as! String
            request.embedExtras = i["embedExtras"] as! Bool
            request.cookiesBrowser = i["cookiesBrowser"] as! String
            request.speedLimit = i["speedLimit"] as! String
            request.proxy = i["proxy"] as! String
            request.noPlaylist = i["noPlaylist"] as! Bool
            XCTAssertEqual(builder.download(request, ffmpeg: i["ffmpeg"] as! String, deno: optionalString(i["deno"])),
                           c["expect"] as! [String], c["name"] as! String)
        }
        for case let c as [String: Any] in all["info"] as! [Any] {
            let i = c["input"] as! [String: Any]
            XCTAssertEqual(builder.info(url: i["url"] as! String, deno: optionalString(i["deno"]), noPlaylist: i["noPlaylist"] as! Bool,
                                        cookiesBrowser: i["cookiesBrowser"] as! String, proxy: i["proxy"] as! String),
                           c["expect"] as! [String], c["name"] as! String)
        }
        for case let c as [String: Any] in all["sections"] as! [Any] {
            let got = ArgumentBuilder.section(start: c["start"] as! String, end: c["end"] as! String)
            let want: Section
            switch c["expect"] {
            case let s as String where s == "invalid": want = .invalid
            case let s as String: want = .range(s)
            default: want = .whole
            }
            XCTAssertEqual(got, want, "\(c["start"]!)–\(c["end"]!)")
        }
        for case let c as [String: Any] in all["subtitleLanguages"] as! [Any] {
            XCTAssertEqual(ArgumentBuilder.cleanLanguages(c["input"] as! String), c["expect"] as! String)
        }
        for case let c as [String: Any] in all["speedLimits"] as! [Any] {
            XCTAssertEqual(ArgumentBuilder.cleanSpeed(c["input"] as! String), optionalString(c["expect"]), c["input"] as! String)
        }
        for case let c as [String: Any] in all["proxies"] as! [Any] {
            XCTAssertEqual(ArgumentBuilder.cleanProxy(c["input"] as! String), optionalString(c["expect"]), c["input"] as! String)
        }
    }

    func testVideoInfo() throws {
        for case let c as [String: Any] in try cases("info-cases.json")["cases"] as! [Any] {
            let got = VideoInfo.parse(c["json"] as! [String: Any])
            let e = c["expect"] as! [String: Any]
            let name = c["name"] as! String
            XCTAssertEqual(got.isPlaylist, e["isPlaylist"] as! Bool, name)
            XCTAssertEqual(got.id, e["id"] as! String, name)
            XCTAssertEqual(got.title, e["title"] as! String, name)
            XCTAssertEqual(got.channel, optionalString(e["channel"]), name)
            XCTAssertEqual(got.duration, optionalDouble(e["duration"]), name)
            XCTAssertEqual(got.thumbnail, optionalString(e["thumbnail"]), name)
            XCTAssertEqual(got.url, optionalString(e["url"]), name)
            XCTAssertEqual(got.subtitleLanguages, e["subtitleLanguages"] as! [String], name)
            XCTAssertEqual(got.maxHeight, (e["maxHeight"] as? NSNumber)?.intValue, name)
            if let q = e["qualities"] as? [[String: Any]] {
                XCTAssertEqual(got.qualities, q.map { QualityLevel(height: ($0["height"] as! NSNumber).intValue,
                                                                   fps: ($0["fps"] as? NSNumber)?.intValue) }, name)
            }
            if e.keys.contains("audioKbps") {
                XCTAssertEqual(got.audioKbps, (e["audioKbps"] as? NSNumber)?.intValue, name)
            }
            if let sizes = e["sizes"] as? [String: NSNumber] {
                for p in files.presets.presets {
                    let size = p.isAvailable(in: got) ? got.size(of: p) : nil
                    XCTAssertEqual(size, sizes[p.id]?.doubleValue, "\(name): \(p.id)")
                }
            }
            let entries = (e["entries"] as! [[String: Any]]).map {
                PlaylistEntry(id: $0["id"] as! String, title: $0["title"] as! String, url: $0["url"] as! String,
                              duration: optionalDouble($0["duration"]))
            }
            XCTAssertEqual(got.entries, entries, name)
        }
    }

    func testDuplicates() throws {
        let all = try cases("duplicate-cases.json")
        func list(_ key: String) -> [[String: Any]] { all[key] as! [[String: Any]] }
        for c in list("sites") {
            XCTAssertEqual(files.sites.site(of: c["url"] as! String)?.name, optionalString(c["site"]), c["url"] as! String)
        }
        for c in list("videoKeys") { XCTAssertEqual(Links.videoKey(c["url"] as! String), c["key"] as! String) }
        for c in list("versions") {
            let preset = files.presets.preset(id: c["preset"] as! String)
            let v = Version(preset: preset, best: (c["height"] as? NSNumber)?.intValue, container: c["container"] as! String,
                            start: c["start"] as! String, end: c["end"] as! String)
            XCTAssertEqual(v.text, c["version"] as! String)
            XCTAssertEqual(Version(v.text), v)
            XCTAssertEqual(v.tag(for: preset), c["tag"] as! String)
        }
        for c in list("same") {
            let saved = c["saved"] as! [String: Any], wanted = c["wanted"] as! [String: Any]
            let row = HistoryEntry(title: "", url: "", format: saved["preset"] as! String, path: saved["path"] as! String, date: Date(),
                                   status: "done", version: saved["version"] as! String)
            let want = try XCTUnwrap(Version(wanted["version"] as! String))
            XCTAssertEqual(row.savedVersion(files.presets).isSame(as: want, preset: row.format, otherPreset: wanted["preset"] as! String),
                           c["same"] as! Bool, c["name"] as! String)
        }
        for c in list("suffixes") {
            XCTAssertEqual(FileNames.freeSuffix(names: c["names"] as! [String], stem: c["stem"] as! String, tag: c["tag"] as! String),
                           c["suffix"] as! String)
        }
        let builder = ArgumentBuilder(presets: files.presets, progress: files.progress)
        for c in list("templates") {
            XCTAssertEqual(builder.withSuffix(c["template"] as! String, c["suffix"] as! String), c["expect"] as! String)
        }
    }

    func testPageIcons() throws {
        for case let c as [String: Any] in try cases("icon-cases.json")["cases"] as! [Any] {
            XCTAssertEqual(PageIcon.find(in: c["html"] as! String), optionalString(c["icon"]), c["name"] as! String)
        }
    }

    func testStringsMatch() throws {
        let en = try XCTUnwrap(files.strings["en"]), ta = try XCTUnwrap(files.strings["ta"])
        XCTAssertEqual(Set(en.keys), Set(ta.keys))
        for p in files.presets.presets {
            XCTAssertNotNil(en[p.label], p.label)
            if let help = p.help { XCTAssertNotNil(en[help], help) }
        }
        let s = Strings(table: files.strings, language: "ta")
        XCTAssertEqual(Strings(table: files.strings, language: "en").t("playlist.download", ["count": "3"]), "Download 3")
        XCTAssertNotEqual(s.t("nav.download"), "nav.download")
        XCTAssertEqual(Strings(table: files.strings, language: "xx").language, "en")
    }
}

final class CoreTests: XCTestCase {
    func testOverallProgress() {
        XCTAssertNil(ProgressParser.overall(finishedParts: 0, current: nil, expectedParts: 2))
        XCTAssertEqual(ProgressParser.overall(finishedParts: 0, current: 0.5, expectedParts: 2) ?? 0, 0.475, accuracy: 0.0001)
        XCTAssertEqual(ProgressParser.overall(finishedParts: 1, current: 0.5, expectedParts: 2) ?? 0, 0.975, accuracy: 0.0001)
        XCTAssertEqual(ProgressParser.overall(finishedParts: 0, current: 0.5, expectedParts: 1), 0.5)
        XCTAssertEqual(ProgressParser.overall(finishedParts: 3, current: 1, expectedParts: 2), 1)
    }

    func testDuration() {
        XCTAssertEqual(Formatting.duration(19), "0:19")
        XCTAssertEqual(Formatting.duration(725), "12:05")
        XCTAssertEqual(Formatting.duration(3723), "1:02:03")
        XCTAssertEqual(Formatting.duration(nil), "")
        XCTAssertEqual([900, 28_700_000, 245_300_000, 1_200_000_000].map { Formatting.bytes($0) }, ["900 bytes", "29 MB", "245 MB", "1.2 GB"])
        let same = Formatting.pair(255_000_000, of: 412_000_000)
        XCTAssertEqual(same.done + " of " + same.total, "255 of 412 MB")
        let mixed = Formatting.pair(456_000_000, of: 1_200_000_000)
        XCTAssertEqual(mixed.done + " of " + mixed.total, "456 MB of 1.2 GB")
    }

    func testErrorDetail() {
        XCTAssertEqual(ErrorClassifier.detail(from: "WARNING: x\nERROR: [youtube] a: Video unavailable\n"), "[youtube] a: Video unavailable")
        XCTAssertEqual(ErrorClassifier.detail(from: "Traceback\nboom\n"), "boom")
    }

    func testSHA256() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("fetchmark-sha-\(UUID().uuidString)")
        try Data("abc".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertEqual(try Checksums.sha256(of: url), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    func testSizeOfAPart() {
        let info = VideoInfo(isPlaylist: false, id: "", title: "", channel: nil, duration: 200, thumbnail: nil, url: nil, subtitleLanguages: [],
                             maxHeight: 720, entries: [], qualities: [QualityLevel(height: 720, fps: 30)],
                             formats: [SiteFormat(height: 720, vcodec: "h264", acodec: "aac", bytes: 1000)])
        let p = Preset(id: "video-720", kind: "video", label: "", help: nil, height: 720, format: "", args: [], thumbnail: nil)
        XCTAssertEqual(info.size(of: p), 1000)
        XCTAssertEqual(info.size(of: p, start: "0:50", end: "1:40"), 250)
        XCTAssertEqual(info.size(of: p, start: "2:30"), 250)
        XCTAssertEqual(info.size(of: p, end: "10:00"), 1000)
    }

    func testQueueStore() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("fetchmark-queue-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let store = QueueStore(file: file)
        XCTAssertEqual(store.load(), [])
        var request = DownloadRequest(url: "https://youtu.be/x", presetID: "video-1080", folder: "/tmp", template: "%(title)s.%(ext)s")
        request.suffix = " (2)"
        request.proxy = "http://user:secret@example.com"
        request.cookiesBrowser = "firefox"
        store.save([SavedDownload(request: request, title: "தமிழ்", best: 2160, fraction: 0.4, started: true, replaces: "/tmp/a.mp4")])
        XCTAssertFalse(try String(contentsOf: file, encoding: .utf8).contains("secret"))
        let back = try XCTUnwrap(store.load().first)
        XCTAssertEqual(back.title, "தமிழ்")
        XCTAssertEqual(back.request.suffix, " (2)")
        XCTAssertEqual(back.request.proxy, "")
        XCTAssertEqual(back.fraction, 0.4)
        try Data("not json".utf8).write(to: file)
        XCTAssertEqual(store.load(), [])
        store.save([])
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func testReplace() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("fetchmark-replace-\(UUID().uuidString)")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        func put(_ name: String, _ text: String) throws -> String {
            let u = dir.appendingPathComponent(name)
            try Data(text.utf8).write(to: u)
            return u.path
        }
        func read(_ name: String) -> String? { try? String(contentsOf: dir.appendingPathComponent(name), encoding: .utf8) }

        // The same type, with subtitles beside it.
        let old = try put("Clip 1.5.mp4", "old"); _ = try put("Clip 1.5.en.srt", "old subs"); _ = try put("Clip 1.5 extra.mp4", "other")
        let new = try put("Clip 1.5 (2).mp4", "new"); _ = try put("Clip 1.5 (2).en.srt", "new subs")
        XCTAssertEqual(try FileNames.replace(old, with: new), old)
        XCTAssertEqual(read("Clip 1.5.mp4"), "new")
        XCTAssertEqual(read("Clip 1.5.en.srt"), "new subs")
        XCTAssertEqual(read("Clip 1.5 extra.mp4"), "other")
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: dir.path).count, 3)

        // Another type, where a file the user wasn't asked about already has that name.
        let webm = try put("A.webm", "old"); _ = try put("A.mp4", "not asked about"); let mp4 = try put("A (2).mp4", "new")
        let end = try FileNames.replace(webm, with: mp4)
        XCTAssertEqual(read("A.mp4"), "not asked about")
        XCTAssertNil(read("A.webm"))
        XCTAssertEqual(try String(contentsOfFile: end, encoding: .utf8), "new")

        // The old file is already gone.
        let late = try put("B (2).mp4", "new")
        XCTAssertEqual(try FileNames.replace(dir.appendingPathComponent("B.mp4").path, with: late), dir.appendingPathComponent("B.mp4").path)
        XCTAssertEqual(read("B.mp4"), "new")
    }

    func testHistoryKnowsWhatWasSaved() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("fetchmark-saved-\(UUID().uuidString).sqlite").path
        defer { try? FileManager.default.removeItem(atPath: path) }
        // A history file from 0.1.0, without the version column, opens and gains it.
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(path, &db), SQLITE_OK)
        XCTAssertEqual(sqlite3_exec(db, """
            CREATE TABLE downloads (id INTEGER PRIMARY KEY AUTOINCREMENT, title TEXT NOT NULL, url TEXT NOT NULL, format TEXT NOT NULL,
                path TEXT NOT NULL, date REAL NOT NULL, status TEXT NOT NULL);
            INSERT INTO downloads (title, url, format, path, date, status) VALUES ('Old', 'https://youtu.be/x?si=1', 'video-720', '/tmp/old.mp4', 100, 'done');
            """, nil, nil, nil), SQLITE_OK)
        sqlite3_close(db)
        for _ in 0..<2 { _ = try HistoryStore(path: path) }
        let store = try HistoryStore(path: path)
        try store.add(HistoryEntry(title: "New", url: "https://www.youtube.com/watch?v=x", format: "video-best", path: "/tmp/new.mp4",
                                   date: Date(timeIntervalSince1970: 200), status: "done", version: "1080|mp4|"))
        try store.add(HistoryEntry(title: "Failed", url: "https://youtu.be/x", format: "video-best", path: "", date: Date(), status: "failed"))
        XCTAssertEqual(store.finishedByVideo()["youtube:x"]?.map(\.title), ["New", "Old"])
        XCTAssertEqual(store.finishedByVideo()["youtube:x"]?.map(\.version), ["1080|mp4|", ""])
        XCTAssertEqual(store.finished(at: "/tmp/old.mp4")?.title, "Old")
        XCTAssertNil(store.finished(at: "/tmp/none.mp4"))
    }

    func testHistory() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("fetchmark-history-\(UUID().uuidString).sqlite").path
        defer { try? FileManager.default.removeItem(atPath: path) }
        let store = try HistoryStore(path: path)
        let old = try store.add(HistoryEntry(title: "Me at the zoo", url: "https://youtu.be/jNQXAC9IVRw", format: "video-best",
                                             path: "/tmp/zoo.mp4", date: Date(timeIntervalSince1970: 100), status: "done"))
        try store.add(HistoryEntry(title: "தமிழ் பாடம் 100%", url: "https://youtu.be/x", format: "audio-mp3",
                                   path: "/tmp/x.mp3", date: Date(timeIntervalSince1970: 200), status: "done"))
        XCTAssertEqual(store.search("").map(\.title), ["தமிழ் பாடம் 100%", "Me at the zoo"])
        XCTAssertEqual(store.search("zoo").map(\.title), ["Me at the zoo"])
        XCTAssertEqual(store.search("தமிழ்").count, 1)
        XCTAssertEqual(store.search("100%").count, 1)
        XCTAssertEqual(store.search("0%").count, 1)
        XCTAssertEqual(store.search("_").count, 0)
        try store.delete(id: old)
        XCTAssertEqual(store.search("").count, 1)
        try store.clear()
        XCTAssertTrue(store.search("").isEmpty)
    }
}
