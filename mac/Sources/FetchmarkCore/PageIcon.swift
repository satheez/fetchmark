import Foundation

/// Finds the icon a site's page names for itself. The rules are in shared/icons.md,
/// and the cases in shared/tests/icon-cases.json.
public enum PageIcon {
    public static func find(in html: String) -> String? {
        guard let links = try? NSRegularExpression(pattern: #"<link\b[^>]*>"#, options: .caseInsensitive) else { return nil }
        var best: (href: String, size: Int)?
        for m in links.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
            guard let r = Range(m.range, in: html) else { continue }
            let tag = String(html[r])
            let rel = (attribute("rel", in: tag) ?? "").lowercased().split(whereSeparator: \.isWhitespace)
            let touch = rel.contains("apple-touch-icon") || rel.contains("apple-touch-icon-precomposed")
            guard touch || rel.contains("icon"),
                  let href = attribute("href", in: tag)?.replacingOccurrences(of: "&amp;", with: "&"), !href.isEmpty else { continue }
            if attribute("type", in: tag)?.lowercased().contains("svg") == true || matches(#"\.svg(\?|$)"#, href) { continue }
            if matches("^[a-z][a-z0-9+.-]*:", href) && !matches("^https:", href) { continue }
            let sizes = (attribute("sizes", in: tag) ?? "").lowercased().split(whereSeparator: \.isWhitespace)
                .compactMap { $0.split(separator: "x").first.flatMap { Int($0) } }
            let size = sizes.max() ?? (touch ? 180 : 16)
            if let b = best {
                guard b.size < 64 ? size > b.size : (size >= 64 && size < b.size) else { continue }
            }
            best = (href, size)
        }
        return best?.href
    }

    private static func matches(_ pattern: String, _ s: String) -> Bool {
        s.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func attribute(_ name: String, in tag: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: "\\s\(name)\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)'|([^\\s>]+))", options: .caseInsensitive),
              let m = re.firstMatch(in: tag, range: NSRange(tag.startIndex..., in: tag)) else { return nil }
        for i in 1...3 { if let r = Range(m.range(at: i), in: tag) { return String(tag[r]) } }
        return nil
    }
}
