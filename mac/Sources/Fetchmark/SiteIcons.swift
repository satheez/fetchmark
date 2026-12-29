import AppKit
import FetchmarkCore
import SwiftUI

/// The icons of the sites links come from, loaded from the sites themselves and kept for a month.
/// No site's logo is part of Fetchmark. The rules are in shared/icons.md.
@MainActor
final class SiteIcons: ObservableObject {
    /// By site: "youtube.com".
    @Published private var images: [String: NSImage] = [:]
    private var asked: Set<String> = []
    private let sites: SitesSpec
    private static let keepFor: TimeInterval = 30 * 86_400
    private nonisolated static let largestPage = 1_500_000, largestIcon = 1_000_000

    init(sites: SitesSpec) { self.sites = sites }

    /// The site's main address: one of the popular sites', or the link's own host.
    private func host(of url: String) -> String? {
        if let site = sites.site(of: url) { return site.hosts.first }
        guard let host = URL(string: url)?.host?.lowercased() else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// True for the sites in the popular list, whose icon can be loaded as soon as a link is looked up.
    func isPopular(_ url: String) -> Bool { sites.site(of: url) != nil }

    /// The icon, when it's already here. Looking never goes online.
    func icon(for url: String) -> NSImage? { host(of: url).flatMap { images[$0] } }
    func icon(site: Site) -> NSImage? { site.hosts.first.flatMap { images[$0] } }

    /// Reads the icons kept from earlier.
    func restore() {
        for file in (try? FileManager.default.contentsOfDirectory(at: Paths.icons, includingPropertiesForKeys: nil)) ?? [] {
            if let image = NSImage(contentsOf: file), image.isValid { images[file.lastPathComponent] = image }
        }
    }

    /// Loads the icon of a link's site if there is none, or it's old. Quietly does nothing when that fails.
    /// The request can't go through the proxy in Settings, so with a proxy set it isn't made.
    func load(for url: String, proxy: String) {
        guard proxy.isEmpty, let host = host(of: url), !asked.contains(host) else { return }
        asked.insert(host)
        let file = Paths.icons.appendingPathComponent(host)
        if images[host] != nil, let saved = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date,
           Date().timeIntervalSince(saved) < Self.keepFor { return }
        Task {
            guard let data = await Self.fetch(host), let image = NSImage(data: data), image.isValid else { return }
            images[host] = image
            Paths.ensure(Paths.icons)
            try? data.write(to: file, options: .atomic)
        }
    }

    private nonisolated static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral   // no cookies, nothing kept
        c.timeoutIntervalForRequest = 10
        c.timeoutIntervalForResource = 20
        return URLSession(configuration: c)
    }()

    private nonisolated static func fetch(_ host: String) async -> Data? {
        guard let home = URL(string: "https://\(host)/") else { return nil }
        var places: [URL] = []
        if let (data, response) = try? await get(home, limit: largestPage, stopAt: Data("</head>".utf8)),
           let href = PageIcon.find(in: String(decoding: data, as: UTF8.self)),
           let icon = URL(string: href, relativeTo: response.url ?? home)?.absoluteURL, icon.scheme == "https" {
            places.append(icon)
        }
        if let plain = URL(string: "https://\(host)/favicon.ico") { places.append(plain) }
        for place in places {
            if let (data, _) = try? await get(place, limit: largestIcon), !data.isEmpty, NSImage(data: data)?.isValid == true { return data }
        }
        return nil
    }

    /// Reads up to `limit` bytes, or as far as `stopAt`: a page's icons are named in its head, so the rest isn't needed.
    private nonisolated static func get(_ url: URL, limit: Int, stopAt: Data? = nil) async throws -> (Data, URLResponse) {
        let (bytes, response) = try await session.bytes(from: url)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { throw URLError(.badServerResponse) }
        var data = Data()
        for try await byte in bytes {
            data.append(byte)
            if data.count >= limit { break }
            if let stopAt, byte == stopAt.last, data.suffix(stopAt.count) == stopAt { break }
        }
        return (data, response)
    }
}

/// A site's own icon, or `fallback` while there is none.
struct SiteIcon<Fallback: View>: View {
    @EnvironmentObject var icons: SiteIcons
    let url: String
    var size: CGFloat = 18
    @ViewBuilder let fallback: () -> Fallback

    var body: some View {
        if let image = icons.icon(for: url) {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.2, style: .continuous))
                .accessibilityHidden(true)
        } else {
            fallback()
        }
    }
}
