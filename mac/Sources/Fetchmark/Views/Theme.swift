import FetchmarkCore
import SwiftUI

/// Fetchmark's colours: burgundy for the main action, slate for anything that waits, on light grey.
/// The Windows app has the same ones in App.xaml.
enum Brand {
    static let primary = hex(0x6B1D2E)
    static let primaryPressed = hex(0x551623)
    /// Behind the chosen quality.
    static let primaryTint = hex(0xEDDCDF)

    static let secondary = hex(0x6C7780)
    static let secondaryText = hex(0x48525A)
    static let secondaryTint = hex(0xDDE1E5)

    static let window = hex(0xECEDEF)
    static let sidebar = hex(0xE2E4E7)
    static let card = hex(0xFBFBFC)
    /// Inside text fields and buttons.
    static let field = hex(0xFFFFFF)
    /// Around cards.
    static let line = hex(0xD2D5D9)
    /// Between rows.
    static let rule = hex(0xE1E3E6)
    /// Around fields and buttons.
    static let stroke = hex(0xC3C7CC)
    /// The empty part of a progress bar.
    static let track = hex(0xDDE0E3)
    static let segment = hex(0xE6E8EA)

    static let text = hex(0x1D2023)
    static let softText = hex(0x474D54)
    static let quietText = hex(0x565C63)
    static let danger = hex(0xB3261E)

    private static func hex(_ v: Int) -> Color {
        Color(red: Double(v >> 16 & 0xFF) / 255, green: Double(v >> 8 & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}

/// A light panel with a thin outline.
struct CardBackground: ViewModifier {
    var padding: CGFloat = 20

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Brand.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Brand.line))
    }
}

/// The size and margins of a page's content.
struct PageWidth: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 32)
            .frame(maxWidth: 1104, alignment: .leading)   // 1040 without the margins
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension View {
    func card(padding: CGFloat = 20) -> some View { modifier(CardBackground(padding: padding)) }
    func pageWidth() -> some View { modifier(PageWidth()) }
}

/// The page's name at its top, with the page's own buttons beside it.
struct PageHeader<Actions: View>: View {
    let title: String
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        HStack(spacing: 8) {
            Text(title).font(.system(size: 22, weight: .semibold)).foregroundStyle(Brand.text).lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 12)
            actions()
        }
        .frame(minHeight: 34)
    }
}

/// The heading over a group of choices.
struct SectionTitle: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 14, weight: .semibold)).foregroundStyle(Brand.text)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The main action on a page. There is one at a time.
struct PrimaryButtonStyle: ButtonStyle {
    var height: CGFloat = 34

    func makeBody(configuration: Configuration) -> some View {
        PrimaryButtonBody(configuration: configuration, height: height)
    }

    private struct PrimaryButtonBody: View {
        let configuration: ButtonStyleConfiguration
        let height: CGFloat
        @Environment(\.isEnabled) private var enabled
        @State private var hover = false

        private var large: Bool { height >= 40 }

        var body: some View {
            configuration.label
                .font(.system(size: large ? 15 : 13, weight: .semibold))
                .foregroundStyle(Color.white)
                .lineLimit(1)
                .padding(.horizontal, large ? 24 : 16)
                .frame(height: height)
                .background(configuration.isPressed ? Brand.primaryPressed : Brand.primary.opacity(hover ? 0.92 : 1),
                            in: RoundedRectangle(cornerRadius: large ? 11 : 8, style: .continuous))
                .opacity(enabled ? 1 : 0.4)
                .contentShape(Rectangle())
                .onHover { hover = $0 }
        }
    }
}

/// Every other button.
struct PlainButton: ButtonStyle {
    enum Kind {
        /// White with a thin outline.
        case outline
        /// Slate, for carrying on with something that stopped.
        case resume
        /// Grey without an outline, inside a white field.
        case inField
        /// Just a symbol; grey appears under the pointer.
        case symbol
    }

    var kind = Kind.outline

    func makeBody(configuration: Configuration) -> some View {
        PlainButtonBody(configuration: configuration, kind: kind)
    }

    private struct PlainButtonBody: View {
        let configuration: ButtonStyleConfiguration
        let kind: Kind
        @Environment(\.isEnabled) private var enabled
        @State private var hover = false

        private var fill: Color {
            switch kind {
            case .outline: return configuration.isPressed ? Brand.segment : hover ? Brand.window : Brand.field
            case .resume: return configuration.isPressed || hover ? Brand.line : Brand.secondaryTint
            case .inField: return configuration.isPressed || hover ? Brand.sidebar : Brand.window
            case .symbol: return configuration.isPressed ? Brand.track : hover ? Brand.segment : Color.clear
            }
        }

        private var ink: Color {
            switch kind {
            case .outline, .inField: return Brand.text
            case .resume: return Brand.secondaryText
            case .symbol: return Brand.quietText
            }
        }

        var body: some View {
            configuration.label
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(ink)
                .lineLimit(1)
                .padding(.horizontal, kind == .symbol ? 0 : 14)
                .frame(width: kind == .symbol ? 30 : nil, height: kind == .symbol ? 30 : 34)
                .background(fill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(kind == .outline ? Brand.stroke : Color.clear))
                .opacity(enabled ? 1 : 0.45)
                .contentShape(Rectangle())
                .onHover { hover = $0 }
        }
    }
}

struct Segment<Value: Hashable>: Identifiable {
    let value: Value
    let title: String
    var id: Value { value }
}

/// Two or three choices side by side in a grey track; the chosen one is white.
struct Segments<Value: Hashable>: View {
    let options: [Segment<Value>]
    @Binding var selection: Value

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options) { option in
                let on = option.value == selection
                Button { selection = option.value } label: {
                    Text(option.title)
                        .font(.system(size: 13, weight: on ? .semibold : .medium))
                        .lineLimit(1)
                        .foregroundStyle(on ? Brand.text : Brand.softText)
                        .padding(.horizontal, 14)
                        .frame(height: 28)
                        .background(on ? Brand.field : Color.clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Brand.segment, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .fixedSize()
    }
}

/// A thin progress bar. With no fraction it shows a moving stripe.
struct ProgressBar: View {
    var fraction: Double?
    /// Slate when nothing is moving.
    var stopped = false
    @State private var phase: CGFloat = -0.35
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Rectangle().fill(Brand.track)
                if let fraction {
                    Rectangle().fill(stopped ? Brand.secondary : Brand.primary)
                        .frame(width: geo.size.width * min(max(fraction, 0), 1))
                        .animation(.easeOut(duration: 0.3), value: fraction)
                } else if reduceMotion {
                    Rectangle().fill(Brand.primary.opacity(0.45))
                } else {
                    Rectangle().fill(Brand.primary)
                        .frame(width: geo.size.width * 0.35)
                        .offset(x: geo.size.width * phase)
                        .onAppear {
                            withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) { phase = 0.65 }
                        }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
        }
        .frame(height: 5)
    }
}

/// A tile with a symbol, where a site's icon or a picture would go.
struct SymbolTile: View {
    let symbol: String
    var size: CGFloat = 26

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.46, weight: .medium))
            .foregroundStyle(Brand.secondaryText)
            .frame(width: size, height: size)
            .background(Brand.secondaryTint, in: RoundedRectangle(cornerRadius: size * 0.25, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// A video's picture with its length, or a grey tile when there is none.
struct Thumbnail: View {
    let url: String?
    var width: CGFloat = 184
    var duration: Double?

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            ZStack {
                Rectangle().fill(Brand.secondaryTint)
                Image(systemName: "play.fill").font(.system(size: width / 7)).foregroundStyle(Brand.secondary)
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
                    .font(.system(size: 11, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Brand.text, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .padding(6)
            }
        }
        .frame(width: width, height: width * 9 / 16)
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        // A picture filled into a smaller frame would still take clicks outside it.
        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .allowsHitTesting(false)
    }
}

/// What a page shows while it has nothing: one line and, if there is something to do, a button.
struct EmptyPage<Action: View>: View {
    let icon: String
    let text: String
    @ViewBuilder var action: () -> Action

    var body: some View {
        VStack(spacing: 14) {
            SymbolTile(symbol: icon, size: 48)
            Text(text).font(.system(size: 14)).foregroundStyle(Brand.quietText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 380)
            action().padding(.top, 2)
        }
        .padding(.vertical, 36)
        .frame(maxWidth: .infinity)
        .card()
    }
}

extension View {
    /// The grey words in an empty text field. The system's own prompt ignores its colour and is too pale to read on white.
    func prompt(_ words: String, when empty: Bool, alignment: Alignment = .leading) -> some View {
        background(alignment: alignment) {
            if empty { Text(words).foregroundStyle(Brand.quietText).lineLimit(1).accessibilityHidden(true) }
        }
    }
}

/// A text field with a thin outline that turns burgundy while you type in it.
struct OutlinedField: View {
    let prompt: String
    @Binding var text: String
    var label = ""
    var invalid = false
    var centered = false
    var icon: String?
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            if let icon { Image(systemName: icon).font(.system(size: 12, weight: .medium)).foregroundStyle(Brand.quietText).accessibilityHidden(true) }
            TextField("", text: $text)
                .textFieldStyle(.plain)
                .foregroundStyle(Brand.text)
                .multilineTextAlignment(centered ? .center : .leading)
                .focused($focused)
                .prompt(prompt, when: text.isEmpty, alignment: centered ? .center : .leading)
                .font(.system(size: 13))
                .accessibilityLabel(label)
        }
        .padding(.horizontal, 10)
        .frame(height: 34)
        .background(Brand.field, in: RoundedRectangle(cornerRadius: 8, style: .circular))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .circular)
            .strokeBorder(invalid ? Brand.danger : focused ? Brand.primary : Brand.stroke, lineWidth: focused || invalid ? 1.5 : 1))
    }
}
