import Foundation

public enum Formatting {
    /// 0:19, 12:05, 1:02:03
    public static func duration(_ seconds: Double?) -> String {
        guard let seconds, seconds.isFinite, seconds >= 0 else { return "" }
        let total = Int(seconds.rounded())
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    /// "245 MB", "1.2 GB": one decimal only below 10, the same as on Windows.
    public static func bytes(_ value: Double?) -> String {
        guard var value, value.isFinite, value >= 0 else { return "" }
        let units = ["bytes", "KB", "MB", "GB", "TB"]
        var i = 0
        while value >= 1000, i < units.count - 1 { value /= 1000; i += 1 }
        return String(format: i > 0 && value < 10 ? "%.1f" : "%.0f", locale: Locale.current, value) + " " + units[i]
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
