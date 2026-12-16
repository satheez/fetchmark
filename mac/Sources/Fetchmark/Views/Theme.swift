import FetchmarkCore
import SwiftUI

/// Colours from the logo, and small views the pages share.
enum Brand {
    static let violet = Color(red: 91 / 255, green: 33 / 255, blue: 182 / 255)
    static let pink = Color(red: 219 / 255, green: 39 / 255, blue: 119 / 255)
    static let orange = Color(red: 249 / 255, green: 115 / 255, blue: 22 / 255)
    static let gradient = LinearGradient(colors: [violet, pink, orange], startPoint: .topLeading, endPoint: .bottomTrailing)

    /// Two colours picked from a title, so each placeholder picture looks different.
    static func placeholder(for seed: String) -> LinearGradient {
        let palettes: [(Color, Color)] = [
            (violet, pink), (pink, orange), (Color(red: 0.05, green: 0.55, blue: 0.75), Color(red: 0.2, green: 0.8, blue: 0.6)),
            (Color(red: 0.25, green: 0.3, blue: 0.85), Color(red: 0.55, green: 0.35, blue: 0.95)),
            (Color(red: 0.95, green: 0.45, blue: 0.3), Color(red: 0.98, green: 0.75, blue: 0.25)),
        ]
        let sum = seed.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
        let (a, b) = palettes[sum % palettes.count]
        return LinearGradient(colors: [a, b], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// A rounded panel that follows light and dark mode.
struct CardBackground: ViewModifier {
    var padding: CGFloat = 18
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(nsColor: .controlBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
            .shadow(color: .black.opacity(0.06), radius: 6, y: 2)
    }
}

extension View {
    func card(padding: CGFloat = 18) -> some View { modifier(CardBackground(padding: padding)) }
}

/// A choice shown as a tile: a title, an optional note, and a check when picked.
struct ChoiceTile: View {
    let title: String
    let note: String?
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(title).font(.headline).lineLimit(1).minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(selected ? Brand.pink : Color.secondary.opacity(0.5))
                }
                if let note {
                    Text(note).font(.caption).foregroundStyle(.secondary).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .frame(minHeight: note == nil ? 40 : 62)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(selected ? Brand.pink.opacity(0.12) : Color.primary.opacity(0.04)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(selected ? Brand.pink : Color.primary.opacity(0.1), lineWidth: selected ? 1.5 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A small rounded label.
struct Pill: View {
    let text: String
    var systemImage: String?
    var tint: Color = .secondary

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage { Image(systemName: systemImage) }
            Text(text)
        }
        .font(.caption.weight(.medium))
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .foregroundStyle(tint)
        .background(Capsule().fill(tint.opacity(0.13)))
    }
}

/// A video's picture, or a coloured placeholder with a play symbol.
struct Thumbnail: View {
    let url: String?
    var seed: String = ""
    var width: CGFloat = 200
    var duration: Double?

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            ZStack {
                Rectangle().fill(Brand.placeholder(for: seed)).opacity(0.85)
                Image(systemName: "play.fill").font(.system(size: width / 7)).foregroundStyle(.white.opacity(0.9))
                if let url, let u = URL(string: url) {
                    AsyncImage(url: u) { image in
                        image.resizable().aspectRatio(contentMode: .fill)
                    } placeholder: { Color.clear }
                }
            }
            .frame(width: width, height: width * 9 / 16)
            .clipped()
            if let duration, duration > 0 {
                Text(Formatting.duration(duration))
                    .font(.caption2.weight(.semibold)).monospacedDigit()
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 4).fill(.black.opacity(0.72)))
                    .foregroundStyle(.white)
                    .padding(6)
            }
        }
        .frame(width: width, height: width * 9 / 16)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
