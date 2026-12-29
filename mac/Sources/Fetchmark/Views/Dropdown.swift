import SwiftUI

/// One choice in a list: a title and an optional note under it.
struct DropdownItem<Value: Hashable>: Identifiable {
    let value: Value
    let title: String
    var note: String?
    var id: Value { value }
}

/// A field that opens its choices in a small panel just under it. The panel floats over the page,
/// so the page never moves, and a long list scrolls inside the panel instead of running off the window.
struct Dropdown<Value: Hashable>: View {
    let items: [DropdownItem<Value>]
    @Binding var selection: Value
    /// What the field is for, for VoiceOver.
    let label: String

    @State private var open = false
    @State private var hover = false

    private var title: String { items.first { $0.value == selection }?.title ?? "" }

    var body: some View {
        Button { open.toggle() } label: {
            HStack(spacing: 8) {
                Text(title).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 4)
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold)).foregroundStyle(Brand.quietText)
            }
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Brand.text)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity)
            .frame(height: 34)
            .background(hover && !open ? Brand.window : Brand.field, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(open ? Brand.primary : Brand.stroke, lineWidth: open ? 1.5 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .accessibilityLabel(label)
        .accessibilityValue(title)
        .popover(isPresented: $open, arrowEdge: .bottom) {
            DropdownList(items: items, isSelected: { $0 == selection }) { value in
                selection = value
                open = false
            }
            .frame(width: 280)
        }
    }
}

/// One line under Options: a name, what's chosen, and a panel to change it. The whole line opens the panel.
struct OptionRow<Panel: View>: View {
    let title: String
    let value: String
    var enabled = true
    var invalid = false
    var last = false
    /// Gets a way to close itself, for lists where picking one is all there is to do.
    @ViewBuilder let panel: (@escaping () -> Void) -> Panel
    @State private var open = false
    @State private var hover = false

    var body: some View {
        Button { open.toggle() } label: {
            HStack(spacing: 12) {
                Text(title).foregroundStyle(Brand.text)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Text(value).fontWeight(.semibold)
                    .foregroundStyle(invalid ? Brand.danger : enabled ? Brand.text : Brand.quietText)
                    .multilineTextAlignment(.trailing)
                    .lineLimit(2)
                if enabled {
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(hover || open ? Brand.primary : Brand.quietText)
                }
            }
            .font(.system(size: 14))
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 45, alignment: .leading)
            .overlay(alignment: .bottom) { if !last { Rectangle().fill(Brand.rule).frame(height: 1) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .onHover { hover = $0 }
        .accessibilityLabel(title)
        .accessibilityValue(value)
        .popover(isPresented: $open, arrowEdge: .bottom) {
            panel { open = false }
                .foregroundStyle(Brand.text)
                .tint(Brand.primary)
        }
    }
}

/// A panel's list. It is as tall as its rows up to `maxHeight`, then scrolls, and opens on the picked row.
struct DropdownList<Value: Hashable>: View {
    let items: [DropdownItem<Value>]
    let isSelected: (Value) -> Bool
    var maxHeight: CGFloat = 380
    let pick: (Value) -> Void

    private static var plainRow: CGFloat { 34 }
    private static var noteRow: CGFloat { 48 }
    private static var gap: CGFloat { 2 }
    private static var inset: CGFloat { 6 }

    private var height: CGFloat {
        let rows = items.reduce(0) { $0 + ($1.note == nil ? Self.plainRow : Self.noteRow) }
        return min(rows + Self.gap * CGFloat(max(items.count - 1, 0)) + Self.inset * 2, maxHeight)
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(spacing: Self.gap) {
                    ForEach(items) { item in
                        DropdownRow(item: item, selected: isSelected(item.value),
                                    height: item.note == nil ? Self.plainRow : Self.noteRow) { pick(item.value) }
                            .id(item.value)
                    }
                }
                .padding(Self.inset)
            }
            .scrollIndicators(height >= maxHeight ? .visible : .never)
            .frame(height: height)
            .onAppear {
                if let first = items.first(where: { isSelected($0.value) }), height >= maxHeight {
                    proxy.scrollTo(first.value, anchor: .center)
                }
            }
        }
    }
}

private struct DropdownRow<Value: Hashable>: View {
    let item: DropdownItem<Value>
    let selected: Bool
    let height: CGFloat
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .font(.system(size: 13, weight: selected ? .semibold : .medium))
                        .foregroundStyle(Brand.text)
                        .lineLimit(1)
                    if let note = item.note {
                        Text(note).font(.system(size: 11)).foregroundStyle(Brand.quietText).lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                if selected {
                    Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Brand.primary)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: height)
            .background(selected ? Brand.primaryTint : hover ? Brand.segment : Color.clear,
                        in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
