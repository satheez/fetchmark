import AppKit
import SwiftUI

/// Shown while Fetchmark asks the site about a link: the site on the left, this Mac on the right,
/// a few dots moving between them, and a grey outline of the video card to come.
struct FetchingCard: View {
    let host: String
    /// The site's own icon, when it's here.
    var site: NSImage?
    let text: String
    let here: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// "www.youtube.com/watch?v=…" → "youtube.com".
    static func host(of link: String) -> String {
        guard let h = URL(string: link.trimmingCharacters(in: .whitespacesAndNewlines))?.host else { return "" }
        return h.hasPrefix("www.") ? String(h.dropFirst(4)) : h
    }

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            let t = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate
            VStack(alignment: .leading, spacing: 24) {
                HStack(spacing: 14) {
                    Endpoint(icon: "globe", image: site, label: host.isEmpty ? "…" : host)
                    MovingDots(t: t).frame(height: 8)
                    Endpoint(icon: "laptopcomputer", label: here)
                }
                Text(text).font(.system(size: 14, weight: .semibold)).foregroundStyle(Brand.text)
                    .frame(maxWidth: .infinity)
                Outline().opacity(reduceMotion ? 1 : 0.72 + 0.28 * sin(t * 3))
            }
        }
        .card(padding: 24)
    }
}

private struct Endpoint: View {
    let icon: String
    var image: NSImage?
    let label: String

    var body: some View {
        HStack(spacing: 10) {
            if let image {
                Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fit).frame(width: 26, height: 26)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .accessibilityHidden(true)
            } else {
                SymbolTile(symbol: icon)
            }
            Text(label).font(.system(size: 13, weight: .medium)).foregroundStyle(Brand.softText).lineLimit(1)
        }
        .fixedSize()
    }
}

/// A thin line with dots moving along it from left to right.
private struct MovingDots: View {
    let t: Double

    var body: some View {
        Canvas { ctx, size in
            let y = size.height / 2
            var line = Path()
            line.move(to: CGPoint(x: 0, y: y))
            line.addLine(to: CGPoint(x: size.width, y: y))
            ctx.stroke(line, with: .color(Brand.line), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            for i in 0..<4 {
                let p = (t * 0.4 + Double(i) / 4 + 0.125).truncatingRemainder(dividingBy: 1)
                ctx.opacity = min(1, sin(p * .pi) * 2)
                ctx.fill(Path(ellipseIn: CGRect(x: size.width * p - 3, y: y - 3, width: 6, height: 6)), with: .color(Brand.primary))
            }
        }
    }
}

/// The outline of the video card: a picture, two lines of title, and a few qualities.
private struct Outline: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 20) {
                block(width: 184, height: 103.5, radius: 9)
                VStack(alignment: .leading, spacing: 12) {
                    block(width: 300, height: 16)
                    block(width: 180, height: 12)
                }
            }
            VStack(alignment: .leading, spacing: 14) {
                ForEach([380, 340, 360], id: \.self) { width in block(width: CGFloat(width), height: 14) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityHidden(true)
    }

    private func block(width: CGFloat, height: CGFloat, radius: CGFloat = 5) -> some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Brand.segment).frame(width: width, height: height)
    }
}
