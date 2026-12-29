import Foundation

public struct ProgressUpdate: Equatable, Sendable {
    public var status: String
    public var downloaded: Double?
    public var total: Double?
    public var speed: Double?        // bytes per second
    public var eta: Double?          // seconds
    public var fraction: Double?     // 0…1 for the current file
}

public enum ProgressEvent: Equatable, Sendable {
    case progress(ProgressUpdate)
    case processing
    /// yt-dlp found this file already there, so it didn't download it.
    case exists(path: String)
    case done(path: String)
}

/// Reads the lines yt-dlp prints with our progress template (see shared/progress.md).
public struct ProgressParser: Sendable {
    public let spec: ProgressSpec

    public init(spec: ProgressSpec) { self.spec = spec }

    public func parse(_ raw: String) -> ProgressEvent? {
        let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if line.hasPrefix(spec.donePrefix) {
            let path = String(line.dropFirst(spec.donePrefix.count))
            return path.isEmpty ? nil : .done(path: path)
        }
        if line.hasPrefix(spec.progressPrefix) {
            let parts = line.components(separatedBy: "|")
            guard parts.count >= 7 else { return nil }
            let downloaded = Self.number(parts[2])
            let total = Self.number(parts[3]) ?? Self.number(parts[4])
            var fraction: Double?
            if let d = downloaded, let t = total, t > 0 { fraction = min(1, d / t) }
            return .progress(ProgressUpdate(status: parts[1], downloaded: downloaded, total: total,
                                            speed: Self.number(parts[5]), eta: Self.number(parts[6]), fraction: fraction))
        }
        if line.hasPrefix(spec.existsPrefix), line.hasSuffix(spec.existsSuffix) {
            let path = String(line.dropFirst(spec.existsPrefix.count).dropLast(spec.existsSuffix.count))
            return path.isEmpty ? nil : .exists(path: path)
        }
        if line.hasPrefix("["), let end = line.firstIndex(of: "]") {
            let name = String(line[line.index(after: line.startIndex)..<end])
            if spec.postprocessors.contains(name) { return .processing }
        }
        return nil
    }

    static func number(_ s: String) -> Double? {
        guard s.range(of: #"^-?\d+(\.\d+)?$"#, options: .regularExpression) != nil else { return nil }
        return Double(s)
    }

    /// The whole download's progress, counting finished parts (video, then audio).
    public static func overall(finishedParts: Int, current: Double?, expectedParts: Int) -> Double? {
        guard expectedParts > 0 else { return nil }
        if finishedParts == 0 && current == nil { return nil }
        if expectedParts == 1 || finishedParts >= expectedParts { return min(1, Double(finishedParts) + (current ?? 0)) }
        // The picture is nearly all of a video, and it comes first.
        return finishedParts == 0 ? 0.95 * (current ?? 0) : 0.95 + 0.05 * (current ?? 0)
    }
}

/// Turns yt-dlp's error text into one of shared/errors.json's friendly messages.
public struct ErrorClassifier: Sendable {
    public let rules: ErrorRules

    public init(rules: ErrorRules) { self.rules = rules }

    public func classify(_ text: String) -> (kind: String, message: String) {
        let t = text.lowercased()
        for r in rules.rules where r.phrases.contains(where: { t.contains($0) }) {
            return (r.kind, r.message)
        }
        return (rules.fallback.kind, rules.fallback.message)
    }

    /// The most useful line of yt-dlp's error output: the last "ERROR:" line, without the prefix.
    public static func detail(from stderr: String) -> String {
        let lines = stderr.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if let e = lines.last(where: { $0.hasPrefix("ERROR:") }) {
            return String(e.dropFirst("ERROR:".count)).trimmingCharacters(in: .whitespaces)
        }
        return lines.last ?? ""
    }
}
