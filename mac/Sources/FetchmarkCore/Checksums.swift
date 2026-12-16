import CryptoKit
import Foundation

/// Finds a file's SHA-256 in a checksum file (the "SHA2-256SUMS", "checksums.sha256" or ".sha256" files
/// that yt-dlp, ffmpeg and Deno publish). The same cases are in shared/tests/checksum-cases.json.
public enum Checksums {
    public static func find(in text: String, asset: String) -> String? {
        let lines = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        var found: [(hash: String, count: Int)] = []
        var named = false
        for line in lines {
            let tokens = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            if tokens.contains(where: { baseName($0) == asset }) { named = true }
            guard let hash = tokens.first(where: isHash) else { continue }
            found.append((hash, tokens.count))
            if tokens.contains(where: { $0 != hash && baseName($0) == asset }) { return hash.lowercased() }
        }
        // One hash in the file, alone on its line or with the file named elsewhere (PowerShell's list format).
        if found.count == 1 && (found[0].count == 1 || named) { return found[0].hash.lowercased() }
        return nil
    }

    public static func sha256(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    static func isHash(_ s: String) -> Bool {
        s.count == 64 && s.allSatisfy { $0.isHexDigit }
    }

    static func baseName(_ token: String) -> String {
        var t = token
        if t.hasPrefix("*") { t.removeFirst() }
        return t.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last.map(String.init) ?? t
    }
}
