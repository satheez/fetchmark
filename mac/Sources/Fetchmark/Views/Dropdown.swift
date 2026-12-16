import SwiftUI

/// One choice in a `Dropdown`: a title, an optional note under it, and an optional symbol.
struct DropdownItem<Value: Hashable>: Identifiable {
    let value: Value
    let title: String
    var note: String?
    var icon: String?
    var id: Value { value }
}

/// A field that opens its choices in a small panel just under it. The panel floats over the page,
/// so the page never moves, and a long list scrolls inside the panel instead of running off the window.
struct Dropdown<Value: Hashable>: View {
    let icon: String
    let title: String
    let items: [DropdownItem<Value>]
    let isSelected: (Value) -> Bool
    let pick: (Value) -> Void
    var width: CGFloat = 220
    /// False for lists where several can be picked: the panel stays open.
    var closeOnPick = true
    /// Opens the panel for the screenshots.
    var openOnDemo = false

    @State private var open = false
    @State private var hover = false

    var body: some View {
        Button { open.toggle() } label: {
            HStack(spacing: 8) {
                Image(systemName: icon).foregroundStyle(Brand.pink).frame(width: 16)
                Text(title).lineLimit(1).truncationMode(.tail).foregroundStyle(.primary)
                Spacer(minLength: 4)
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(open ? 180 : 0))
            }
            .font(.system(size: 13, weight: .medium))
            .padding(.horizontal, 12)
            .frame(width: width, height: 36)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(open ? 0.1 : hover ? 0.085 : 0.055)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(open ? AnyShapeStyle(Brand.gradient) : AnyShapeStyle(Color.primary.opacity(0.09)),
                              lineWidth: open ? 1.5 : 1))
            .contentShape(Rectangle())
            .animation(.easeOut(duration: 0.15), value: open)
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .popover(isPresented: $open, arrowEdge: .bottom) {
            DropdownList(items: items, isSelected: isSelected) { value in
                pick(value)
                if closeOnPick { open = false }
            }
            .frame(width: max(width, 240))
        }
        .onAppear { if openOnDemo { open = true } }
        .onChange(of: openOnDemo) { _, on in open = on }
    }
}

extension Dropdown {
    /// A dropdown where exactly one choice is picked.
    init(icon: String, items: [DropdownItem<Value>], selection: Binding<Value>, width: CGFloat = 220, openOnDemo: Bool = false) {
        self.init(icon: icon,
                  title: items.first { $0.value == selection.wrappedValue }?.title ?? "",
                  items: items,
                  isSelected: { $0 == selection.wrappedValue },
                  pick: { selection.wrappedValue = $0 },
                  width: width,
                  openOnDemo: openOnDemo)
    }
}

/// The panel's list. It is as tall as its rows up to `maxHeight`, then scrolls, and opens on the picked row.
private struct DropdownList<Value: Hashable>: View {
    let items: [DropdownItem<Value>]
    let isSelected: (Value) -> Bool
    let pick: (Value) -> Void
    var maxHeight: CGFloat = 380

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
                if let icon = item.icon {
                    Image(systemName: icon)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(selected ? Color.white : Brand.pink)
                        .frame(width: 24, height: 24)
                        .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(selected ? AnyShapeStyle(Brand.gradient) : AnyShapeStyle(Brand.pink.opacity(0.12))))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .font(.system(size: 13, weight: selected ? .semibold : .medium))
                        .lineLimit(1)
                    if let note = item.note {
                        Text(note).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Brand.pink)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: height)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(selected ? Brand.pink.opacity(0.13) : hover ? Color.primary.opacity(0.07) : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(item.note ?? "")
    }
}
