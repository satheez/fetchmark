import FetchmarkCore
import Foundation

/// Downloads yt-dlp, ffmpeg, ffprobe and Deno from their official releases into the app's folder,
/// checks each against its published SHA-256, and updates yt-dlp on request.
@MainActor
final class EngineManager: ObservableObject {
    enum Status: Equatable {
        case missing
        case working(String, Double?)
        case ready
        case failed(String)
    }

    @Published var status: Status = .missing
    @Published var ytdlpVersion: String?
    @Published var ffmpegInstalled = false
    @Published var denoInstalled = false

    let spec: EngineSpec
    let folder: URL
    var strings: () -> Strings

    /// The parts, in install order. Deno lets yt-dlp read YouTube's player; ffprobe helps it convert audio.
    static let components = ["yt-dlp", "ffmpeg", "ffprobe", "deno"]
    static let required: Set<String> = ["yt-dlp", "ffmpeg"]

    init(spec: EngineSpec, folder: URL, strings: @escaping () -> Strings) {
        self.spec = spec
        self.folder = folder
        self.strings = strings
        refresh()
    }

    var ytdlp: URL { folder.appendingPathComponent("yt-dlp") }
    var ffmpeg: URL { folder.appendingPathComponent("ffmpeg") }
    var deno: URL { folder.appendingPathComponent("deno") }
    var isReady: Bool { status == .ready }
    var isWorking: Bool { if case .working = status { return true } else { return false } }

    /// The path to give yt-dlp as --js-runtimes, when Deno is installed.
    var denoPath: String? { denoInstalled ? deno.path : nil }

    static var platformKeys: [String] {
        #if arch(arm64)
        return ["mac-arm64", "mac"]
        #else
        return ["mac-x64", "mac"]
        #endif
    }

    func source(for component: String) -> EngineSpec.Source? {
        guard let sources = spec.components[component] else { return nil }
        for key in Self.platformKeys { if let s = sources[key] { return s } }
        return nil
    }

    func installed(_ component: String) -> Bool {
        guard let s = source(for: component) else { return true }
        return FileManager.default.isExecutableFile(atPath: folder.appendingPathComponent(s.executable).path)
    }

    func refresh() {
        ffmpegInstalled = installed("ffmpeg")
        denoInstalled = installed("deno") && source(for: "deno") != nil
        let ready = Self.required.allSatisfy(installed)
        if !isWorking { status = ready ? .ready : .missing }
        if ready { Task { await self.readVersion() } }
    }

    func readVersion() async {
        guard let r = try? await ProcessRunner.run(ytdlp, ["--version"]), r.status == 0 else { return }
        ytdlpVersion = r.output.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Installs whatever is missing. With `update`, gets the latest yt-dlp even if one is installed.
    func install(update: Bool = false) async {
        guard !isWorking else { return }
        Paths.ensure(folder)
        do {
            for component in Self.components {
                guard let source = source(for: component) else { continue }
                if installed(component) && !(update && component == "yt-dlp") { continue }
                try await install(component, from: source)
            }
            status = .working(strings().t("engine.verifying", ["name": "yt-dlp"]), nil)
            await readVersion()
            status = .missing
            refresh()
        } catch {
            status = .failed(strings().t("engine.failed", ["reason": error.localizedDescription]))
        }
    }

    private func install(_ name: String, from source: EngineSpec.Source) async throws {
        let s = strings()
        status = .working(s.t("engine.downloading", ["name": name]), nil)
        guard let sumsURL = URL(string: source.sums), let fileURL = URL(string: source.url) else {
            throw EngineError.message("Bad address for \(name).")
        }
        let (sumsData, sumsResponse) = try await URLSession.shared.data(from: sumsURL)
        try Self.checkHTTP(sumsResponse, name)
        guard let expected = Checksums.find(in: String(decoding: sumsData, as: UTF8.self), asset: source.asset) else {
            throw EngineError.message(s.t("engine.checksum", ["name": name]))
        }

        let downloaded = try await FileDownloader().download(fileURL) { [weak self] fraction in
            Task { @MainActor in self?.status = .working(s.t("engine.downloading", ["name": name]), fraction) }
        }
        defer { try? FileManager.default.removeItem(at: downloaded) }

        status = .working(s.t("engine.verifying", ["name": name]), nil)
        let actual = try await Task.detached { try Checksums.sha256(of: downloaded) }.value
        guard actual == expected else { throw EngineError.message(s.t("engine.checksum", ["name": name])) }

        let target = folder.appendingPathComponent(source.executable)
        let fm = FileManager.default
        if source.archive {
            let unpacked = fm.temporaryDirectory.appendingPathComponent("fetchmark-\(UUID().uuidString)")
            defer { try? fm.removeItem(at: unpacked) }
            let r = try await ProcessRunner.run(URL(fileURLWithPath: "/usr/bin/ditto"), ["-x", "-k", downloaded.path, unpacked.path])
            guard r.status == 0 else { throw EngineError.message("Couldn't unpack \(name).") }
            for wanted in [source.executable] + (source.alsoExtract ?? []) {
                guard let found = Self.find(wanted, in: unpacked) else { throw EngineError.message("\(wanted) wasn't in the download.") }
                try Self.place(found, at: folder.appendingPathComponent(wanted))
            }
        } else {
            try Self.place(downloaded, at: target, copy: true)
        }
    }

    private static func place(_ file: URL, at target: URL, copy: Bool = false) throws {
        let fm = FileManager.default
        let staging = target.appendingPathExtension("new")
        try? fm.removeItem(at: staging)
        if copy { try fm.copyItem(at: file, to: staging) } else { try fm.moveItem(at: file, to: staging) }
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: staging.path)
        removexattr(staging.path, "com.apple.quarantine", 0)
        if fm.fileExists(atPath: target.path) {
            _ = try fm.replaceItemAt(target, withItemAt: staging)
        } else {
            try fm.moveItem(at: staging, to: target)
        }
    }

    private static func find(_ name: String, in dir: URL) -> URL? {
        guard let e = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: [.isRegularFileKey]) else { return nil }
        for case let url as URL in e where url.lastPathComponent == name {
            if (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true { return url }
        }
        return nil
    }

    nonisolated static func checkHTTP(_ response: URLResponse?, _ name: String) throws {
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw EngineError.message("\(name): the server answered \(http.statusCode).")
        }
    }
}

enum EngineError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case .message(let m) = self { return m } else { return nil } }
}

/// Downloads one file to a temporary place, reporting progress.
final class FileDownloader: NSObject, URLSessionDownloadDelegate {
    private var continuation: CheckedContinuation<URL, Error>?
    private var progress: ((Double?) -> Void)?
    private var session: URLSession?
    private var lastReport = Date.distantPast

    func download(_ url: URL, progress: @escaping (Double?) -> Void) async throws -> URL {
        self.progress = progress
        return try await withCheckedThrowingContinuation { c in
            continuation = c
            let session = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: nil)
            self.session = session
            session.downloadTask(with: url).resume()
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard Date().timeIntervalSince(lastReport) > 0.2 else { return }
        lastReport = Date()
        progress?(totalBytesExpectedToWrite > 0 ? Double(totalBytesWritten) / Double(totalBytesExpectedToWrite) : nil)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        do {
            try EngineManager.checkHTTP(downloadTask.response, downloadTask.originalRequest?.url?.lastPathComponent ?? "download")
            let kept = FileManager.default.temporaryDirectory.appendingPathComponent("fetchmark-dl-\(UUID().uuidString)")
            try FileManager.default.moveItem(at: location, to: kept)
            finish(.success(kept))
        } catch {
            finish(.failure(error))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error { finish(.failure(error)) }
        session.finishTasksAndInvalidate()
    }

    private func finish(_ result: Result<URL, Error>) {
        guard let c = continuation else { return }
        continuation = nil
        c.resume(with: result)
    }
}
