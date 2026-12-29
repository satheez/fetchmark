import Foundation

/// Runs one program (yt-dlp, ffmpeg…) with a list of arguments and reads its output.
/// Arguments go straight to the program, never through a shell.
final class ProcessRunner {
    private let process = Process()
    private var buffer = Data()
    private var stderr = Data()
    private let lock = NSLock()
    private(set) var cancelled = false

    var onLine: ((String) -> Void)?
    var onExit: ((Int32, String) -> Void)?

    func start(_ executable: URL, _ arguments: [String]) throws {
        process.executableURL = executable
        process.arguments = arguments
        var env = ProcessInfo.processInfo.environment
        env["PYTHONIOENCODING"] = "utf-8"
        env["PYTHONUTF8"] = "1"
        // yt-dlp also looks for ffmpeg and Deno on PATH.
        env["PATH"] = executable.deletingLastPathComponent().path + ":" + (env["PATH"] ?? "/usr/bin:/bin")
        // ffmpeg's TLS library doesn't read the macOS keychain, so it can't check https sites
        // unless it's pointed at the system's certificate file.
        if env["SSL_CERT_FILE"] == nil, env["FETCHMARK_NO_CERT_FILE"] == nil,
           FileManager.default.fileExists(atPath: "/etc/ssl/cert.pem") {
            env["SSL_CERT_FILE"] = "/etc/ssl/cert.pem"
        }
        process.environment = env

        let out = Pipe(), err = Pipe()
        process.standardOutput = out
        process.standardError = err
        process.standardInput = FileHandle.nullDevice

        out.fileHandleForReading.readabilityHandler = { [weak self] h in
            let data = h.availableData
            if !data.isEmpty { self?.receive(data) }
        }
        err.fileHandleForReading.readabilityHandler = { [weak self] h in
            let data = h.availableData
            guard let self, !data.isEmpty else { return }
            self.lock.lock()
            if self.stderr.count < 256 * 1024 { self.stderr.append(data) }
            self.lock.unlock()
        }
        process.terminationHandler = { [weak self] p in
            out.fileHandleForReading.readabilityHandler = nil
            err.fileHandleForReading.readabilityHandler = nil
            let rest = out.fileHandleForReading.readDataToEndOfFile()
            let restErr = err.fileHandleForReading.readDataToEndOfFile()
            guard let self else { return }
            if !rest.isEmpty { self.receive(rest) }
            self.lock.lock()
            self.stderr.append(restErr)
            let leftover = self.buffer
            self.buffer = Data()
            let errText = String(decoding: self.stderr, as: UTF8.self)
            self.lock.unlock()
            let status = p.terminationStatus
            DispatchQueue.main.async {
                if !leftover.isEmpty { self.onLine?(String(decoding: leftover, as: UTF8.self)) }
                self.onExit?(status, errText)
            }
        }
        try process.run()
    }

    /// Stops the program the way Ctrl-C does. yt-dlp then stops its own ffmpeg and keeps what it has so far
    /// (the .part files), so the same download can carry on later. If it hangs, it is stopped harder.
    func cancel() {
        cancelled = true
        guard process.isRunning else { return }
        process.interrupt()
        let pid = process.processIdentifier
        // These hold on to the runner, so the program is seen off even when its download has left the list.
        DispatchQueue.global().asyncAfter(deadline: .now() + 3) { [self] in
            if process.isRunning { process.terminate() }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + 6) { [self] in
            guard process.isRunning else { return }
            // yt-dlp is a small launcher with the real program as its child, and SIGKILL isn't passed on.
            let children = Process()
            children.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
            children.arguments = ["-KILL", "-P", "\(pid)"]
            try? children.run()
            children.waitUntilExit()
            kill(pid, SIGKILL)
        }
    }

    private func receive(_ data: Data) {
        lock.lock()
        buffer.append(data)
        var lines: [String] = []
        while let nl = buffer.firstIndex(of: UInt8(ascii: "\n")) {
            lines.append(String(decoding: buffer[buffer.startIndex..<nl], as: UTF8.self))
            buffer.removeSubrange(buffer.startIndex...nl)
        }
        lock.unlock()
        guard !lines.isEmpty else { return }
        DispatchQueue.main.async { [weak self] in
            for line in lines { self?.onLine?(line) }
        }
    }

    /// Runs a program to the end and returns its exit status, output and error text.
    static func run(_ executable: URL, _ arguments: [String]) async throws -> (status: Int32, output: String, error: String) {
        try await ProcessRunner().runToEnd(executable, arguments)
    }

    /// The same, on a runner the caller keeps, so it can `cancel()` it.
    func runToEnd(_ executable: URL, _ arguments: [String]) async throws -> (status: Int32, output: String, error: String) {
        var output: [String] = []
        return try await withCheckedThrowingContinuation { continuation in
            onLine = { output.append($0) }
            onExit = { [self] status, err in
                continuation.resume(returning: (status, output.joined(separator: "\n"), err))
                onLine = nil   // the runner kept itself alive until the program ended
                onExit = nil
            }
            do {
                try start(executable, arguments)
            } catch {
                onExit = nil
                continuation.resume(throwing: error)
            }
        }
    }
}
