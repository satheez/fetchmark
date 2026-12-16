import SwiftUI

/// Shown while Fetchmark asks the site about a link: the site on the left, this Mac on the right,
/// and bits of data flowing between them, over a shimmering outline of the video card to come.
struct FetchingCard: View {
    let host: String
    let text: String
    let here: String

    /// "www.youtube.com/watch?v=…" → "youtube.com".
    static func host(of link: String) -> String {
        guard let h = URL(string: link.trimmingCharacters(in: .whitespacesAndNewlines))?.host else { return "" }
        return h.hasPrefix("www.") ? String(h.dropFirst(4)) : h
    }

    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            VStack(spacing: 22) {
                HStack(spacing: 0) {
                    Endpoint(icon: "globe", label: host.isEmpty ? "…" : host, t: t, delay: 0)
                    DataStream(t: t)
                        .frame(height: 60)
                        .padding(.horizontal, 6)
                        .padding(.bottom, 22)
                    Endpoint(icon: "laptopcomputer", label: here, t: t, delay: 0.8)
                }
                .padding(.horizontal, 10)

                HStack(spacing: 8) {
                    Text(text).font(.system(size: 14, weight: .semibold))
                    Dots(t: t)
                }

                Skeleton(t: t)
            }
            .padding(24)
        }
        .card(padding: 0, radius: 20)
    }
}

/// A round badge with a symbol and rings that ripple outwards.
private struct Endpoint: View {
    let icon: String
    let label: String
    let t: Double
    let delay: Double

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                ForEach(0..<2, id: \.self) { i in
                    let p = ((t + delay + Double(i) * 0.8) / 1.6).truncatingRemainder(dividingBy: 1)
                    Circle()
                        .strokeBorder(Brand.gradient, lineWidth: 2)
                        .frame(width: 56, height: 56)
                        .scaleEffect(1 + p * 0.7)
                        .opacity(1 - p)
                }
                Circle().fill(Brand.gradient).frame(width: 56, height: 56)
                    .shadow(color: Brand.pink.opacity(0.4), radius: 10, y: 4)
                Image(systemName: icon).font(.system(size: 22, weight: .semibold)).foregroundStyle(.white)
            }
            .frame(width: 96, height: 72)
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(width: 120)
        }
    }
}

/// Packets of data travelling along a dashed arc from left to right.
private struct DataStream: View {
    let t: Double

    var body: some View {
        Canvas { ctx, size in
            let mid = size.height / 2
            let lift = size.height * 0.32
            func point(_ p: Double) -> CGPoint {
                CGPoint(x: size.width * p, y: mid - sin(p * .pi) * lift)
            }

            var path = Path()
            path.move(to: point(0))
            for i in 1...40 { path.addLine(to: point(Double(i) / 40)) }
            ctx.stroke(path, with: .color(.secondary.opacity(0.35)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [3, 6],
                                                                                    dashPhase: CGFloat(-t * 18)))

            let colors: [Color] = [Brand.violet, Brand.pink, Brand.orange]
            let count = 7
            for i in 0..<count {
                let p = (t * 0.45 + Double(i) / Double(count)).truncatingRemainder(dividingBy: 1)
                let c = point(p)
                let fade = sin(p * .pi)
                let r = 3 + 3 * fade
                let rect = CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)
                ctx.opacity = fade
                ctx.fill(Path(roundedRect: rect, cornerRadius: r * 0.45), with: .color(colors[i % colors.count]))
            }
        }
    }
}

/// Three dots that rise and fall in turn.
private struct Dots: View {
    let t: Double

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<3, id: \.self) { i in
                let p = sin((t * 5) - Double(i) * 0.7)
                Circle().fill(Brand.gradient).frame(width: 6, height: 6)
                    .offset(y: -3 * max(0, p))
                    .opacity(0.5 + 0.5 * max(0, p))
            }
        }
    }
}

/// The outline of the video card, with a light sweeping across it.
private struct Skeleton: View {
    let t: Double

    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            block(width: 200, height: 112, radius: 12)
            VStack(alignment: .leading, spacing: 10) {
                block(width: 320, height: 16)
                block(width: 220, height: 16)
                block(width: 140, height: 12)
                HStack(spacing: 6) {
                    block(width: 56, height: 22, radius: 11)
                    block(width: 56, height: 22, radius: 11)
                }
                .padding(.top, 4)
            }
            Spacer(minLength: 0)
        }
        .overlay {
            GeometryReader { geo in
                let p = (t / 1.6).truncatingRemainder(dividingBy: 1)
                LinearGradient(colors: [.clear, .white.opacity(0.22), .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: geo.size.width * 0.35)
                    .offset(x: geo.size.width * (p * 1.7 - 0.35))
            }
            .mask(
                HStack(alignment: .top, spacing: 18) {
                    RoundedRectangle(cornerRadius: 12).frame(width: 200, height: 112)
                    VStack(alignment: .leading, spacing: 10) {
                        RoundedRectangle(cornerRadius: 6).frame(width: 320, height: 16)
                        RoundedRectangle(cornerRadius: 6).frame(width: 220, height: 16)
                        RoundedRectangle(cornerRadius: 6).frame(width: 140, height: 12)
                        HStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 11).frame(width: 56, height: 22)
                            RoundedRectangle(cornerRadius: 11).frame(width: 56, height: 22)
                        }
                        .padding(.top, 4)
                    }
                    Spacer(minLength: 0)
                }
            )
            .allowsHitTesting(false)
        }
    }

    private func block(width: CGFloat, height: CGFloat, radius: CGFloat = 6) -> some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(Color.primary.opacity(0.08))
            .frame(width: width, height: height)
    }
}
