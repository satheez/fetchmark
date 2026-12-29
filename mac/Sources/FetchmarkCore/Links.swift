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

    /// A link's host (lower case, no port), path and query parts. No regular expressions: it runs for every video in the history.
    static func split(_ url: String) -> (host: String, path: String, query: [String])? {
        guard let colon = url.range(of: "://"), ["http", "https"].contains(url[..<colon.lowerBound].lowercased()) else { return nil }
        let rest = url[colon.upperBound...].prefix { $0 != "#" }
        let main = rest.prefix { $0 != "?" }
        let query = rest.dropFirst(main.count + 1).split(separator: "&").map(String.init)
        let host = main.prefix { $0 != "/" }
        var name = host.lowercased()
        if let port = name.lastIndex(of: ":"), name[name.index(after: port)...].allSatisfy(\.isNumber) { name = String(name[..<port]) }
        return (name, String(main.dropFirst(host.count)), query)
    }

    /// Bits of a link that only say where it was shared from.
    private static let tracking: Set<String> = ["si", "feature", "fbclid", "gclid", "igsh", "igshid", "ref", "ref_src"]

    /// One key per video, however its link is written: youtu.be/x, /shorts/x and watch?v=x&t=30 are the same.
    /// The same cases are in shared/tests/duplicate-cases.json.
    public static func videoKey(_ url: String) -> String {
        guard let u = split(url) else { return url }
        let prefix = ["www.", "m.", "mobile.", "music."].first { u.host.hasPrefix($0) } ?? ""
        let host = String(u.host.dropFirst(prefix.count))
        let parts = u.path.split(separator: "/").map(String.init)
        if host == "youtu.be", let id = parts.first { return "youtube:" + id }
        if host == "youtube.com" || host == "youtube-nocookie.com" {
            if let v = u.query.first(where: { $0.hasPrefix("v=") })?.dropFirst(2), !v.isEmpty { return "youtube:" + v }
            if parts.count > 1, ["shorts", "live", "embed", "v"].contains(parts[0]) { return "youtube:" + parts[1] }
        }
        let query = u.query.filter {
            let name = ($0.split(separator: "=", omittingEmptySubsequences: false).first ?? "").lowercased()
            return !name.hasPrefix("utm_") && !tracking.contains(name)
        }
        return host + (parts.isEmpty ? "" : "/" + parts.joined(separator: "/")) + (query.isEmpty ? "" : "?" + query.joined(separator: "&"))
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
