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
            let entries = (e["entries"] as! [[String: Any]]).map {
                PlaylistEntry(id: $0["id"] as! String, title: $0["title"] as! String, url: $0["url"] as! String,
                              duration: optionalDouble($0["duration"]))
            }
            XCTAssertEqual(got.entries, entries, name)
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
        XCTAssertEqual(ProgressParser.overall(finishedParts: 0, current: 0.5, expectedParts: 2), 0.25)
        XCTAssertEqual(ProgressParser.overall(finishedParts: 1, current: 0.5, expectedParts: 2), 0.75)
        XCTAssertEqual(ProgressParser.overall(finishedParts: 3, current: 1, expectedParts: 2), 1)
    }

    func testDuration() {
        XCTAssertEqual(Formatting.duration(19), "0:19")
        XCTAssertEqual(Formatting.duration(725), "12:05")
        XCTAssertEqual(Formatting.duration(3723), "1:02:03")
        XCTAssertEqual(Formatting.duration(nil), "")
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
