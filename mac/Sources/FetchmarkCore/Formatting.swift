import Foundation

public enum Formatting {
    /// 0:19, 12:05, 1:02:03
    public static func duration(_ seconds: Double?) -> String {
        guard let seconds, seconds.isFinite, seconds >= 0 else { return "" }
        let total = Int(seconds.rounded())
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    public static func bytes(_ value: Double?) -> String {
        guard let value, value.isFinite, value >= 0 else { return "" }
        return ByteCountFormatter.string(fromByteCount: Int64(value), countStyle: .file)
    }

    /// The two halves of "255 of 412 MB": the first drops its unit when both have the same one.
    public static func pair(_ done: Double, of total: Double) -> (done: String, total: String) {
        let first = bytes(done).split(whereSeparator: \.isWhitespace), second = bytes(total)
        guard first.count == 2, let unit = second.split(whereSeparator: \.isWhitespace).last, unit == first[1] else { return (bytes(done), second) }
        return (String(first[0]), second)
    }

    public static func speed(_ bytesPerSecond: Double?) -> String {
        let b = bytes(bytesPerSecond)
        return b.isEmpty ? "" : b + "/s"
    }
}
