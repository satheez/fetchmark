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

    public static func speed(_ bytesPerSecond: Double?) -> String {
        let b = bytes(bytesPerSecond)
        return b.isEmpty ? "" : b + "/s"
    }
}
