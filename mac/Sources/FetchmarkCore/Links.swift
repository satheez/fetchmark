import Foundation

/// Rules for the link box. The same cases are in shared/tests/url-cases.json.
public enum Links {
    /// The link to use, or nil when it isn't an http or https link.
    /// A link without a scheme ("youtube.com/watch?v=…") gets https:// in front.
    public static func normalize(_ input: String) -> String? {
        var s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty || s.count > 2048 || s.rangeOfCharacter(from: .whitespacesAndNewlines) != nil { return nil }
        if let scheme = firstMatch(#"^([A-Za-z][A-Za-z0-9+.-]*):"#, in: s) {
            if !matches(#"^https?$"#, scheme.lowercased()) { return nil }
        } else {
            guard matches(#"^[A-Za-z0-9]"#, s), matches(#"^[^/]+\.[A-Za-z]{2,}"#, s) else { return nil }
            s = "https://" + s
        }
        guard let range = s.range(of: #"^https?://"#, options: [.regularExpression, .caseInsensitive]) else { return nil }
        let rest = s[range.upperBound...]
        let host = rest.split(maxSplits: 1, omittingEmptySubsequences: false, whereSeparator: { "/?#".contains($0) }).first.map(String.init) ?? ""
        guard !host.isEmpty, matches(#"^[A-Za-z0-9.-]+(:\d+)?$"#, host), host.contains(".") else { return nil }
        return s
    }

    /// True when the link points at one video, even if it also names a playlist
    /// (watch?v=…&list=…), so yt-dlp gets --no-playlist.
    public static func wantsSingleVideo(_ url: String) -> Bool {
        guard let c = URLComponents(string: url) else { return false }
        let host = (c.host ?? "").lowercased()
        if (host == "youtu.be" || host.hasSuffix(".youtu.be")) && c.path.count > 1 { return true }
        if c.queryItems?.contains(where: { $0.name == "v" }) == true { return true }
        return c.path.hasPrefix("/shorts/") || c.path.hasPrefix("/live/")
    }

    static func matches(_ pattern: String, _ s: String) -> Bool {
        s.range(of: pattern, options: .regularExpression) != nil
    }

    static func firstMatch(_ pattern: String, in s: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
              m.numberOfRanges > 1, let r = Range(m.range(at: 1), in: s) else { return nil }
        return String(s[r])
    }
}
