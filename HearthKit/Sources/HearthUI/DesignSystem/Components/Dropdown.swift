import SwiftUI

// A menu the app draws itself, dropping from the control that opens it. A Mac's own menus show neither the symbols
// nor the ticks their items are given, so the menus of a Mac's window are drawn here: a symbol at the head of each
// row, a tick or a chevron at its end, and hairlines between the groups.
//
// The control publishes its menu with `dropdown(isOpen:isTrailing:content:)`; a view that spans the window draws
// whichever is open with `dropdownHost(closeAction:)`, over everything else, and closes it when anything outside it
// is clicked.

/// A menu that is open: where the control that opened it stands, which of its edges the menu lines up with, and what
/// the menu holds.
struct DropdownEntry {
    let anchor: Anchor<CGRect>
    let isTrailing: Bool
    let content: AnyView
}

struct DropdownPreferenceKey: PreferenceKey {
    static var defaultValue: [DropdownEntry] { [] }

    static func reduce(value: inout [DropdownEntry], nextValue: () -> [DropdownEntry]) {
        value.append(contentsOf: nextValue())
    }
}

extension View {
    /// Hangs a menu from this control while `isOpen` is true.
    ///
    /// - Parameter isTrailing: Whether the menu's trailing edge lines up with the control's, as for a control at the
    ///   trailing end of a row; otherwise their leading edges line up.
    func dropdown(isOpen: Bool, isTrailing: Bool = false, @ViewBuilder content: @escaping () -> some View) -> some View {
        anchorPreference(key: DropdownPreferenceKey.self, value: .bounds) { anchor in
            isOpen ? [DropdownEntry(anchor: anchor, isTrailing: isTrailing, content: AnyView(content()))] : []
        }
    }

    /// Draws the menu that is open over this view, and calls `closeAction` when anything outside it is clicked.
    func dropdownHost(closeAction: @escaping () -> Void) -> some View {
        modifier(DropdownHost(closeAction: closeAction))
    }
}

private struct DropdownHost: ViewModifier {
    private static let width: CGFloat = 300
    /// The gap between the control and its menu, and between the menu and the window's edge.
    private static let gap: CGFloat = 6
    private static let margin: CGFloat = 8
    /// The least room beneath a control in which its menu still drops down, growing no taller than the room there
    /// is. With less, as beneath a composer at the foot of the window, the menu opens upwards.
    private static let leastRoomBeneath: CGFloat = 170

    let closeAction: () -> Void

    func body(content: Content) -> some View {
        content.overlayPreferenceValue(DropdownPreferenceKey.self) { entries in
            GeometryReader { proxy in
                if let entry = entries.last {
                    menu(entry, in: proxy)
                }
            }
        }
    }

    private func menu(_ entry: DropdownEntry, in proxy: GeometryProxy) -> some View {
        let control = proxy[entry.anchor]
        let wanted = entry.isTrailing ? control.maxX - Self.width : control.minX
        let leading = min(max(Self.margin, wanted), proxy.size.width - Self.width - Self.margin)
        let below = control.maxY + Self.gap
        let roomBeneath = proxy.size.height - Self.margin - below
        let dropsDown = roomBeneath >= Self.leastRoomBeneath
        return ZStack(alignment: .topLeading) {
            // Everything outside the menu: a click there closes it and does nothing else.
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(perform: closeAction)
                .accessibilityLabel(Strings.closeMenu)
                .accessibilityAddTraits(.isButton)
            // The menu is given the room there is and no more, so a long one scrolls within it; it hangs from the
            // top of that room when it drops down, and stands on the bottom of it when it opens upwards.
            entry.content
                .frame(width: Self.width)
                .frame(maxHeight: dropsDown ? roomBeneath : control.minY - Self.gap - Self.margin, alignment: dropsDown ? .top : .bottom)
                .alignmentGuide(.leading) { _ in -leading }
                .alignmentGuide(.top) { room in
                    dropsDown ? -below : room.height + Self.gap - control.minY
                }
        }
    }
}

/// The surface of a menu, and the column its rows stand in.
struct DropdownPanel<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: HearthRadius.card, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            content
        }
        .padding(.vertical, HearthSpacing.s6)
        .background(HearthColor.card, in: shape)
        .overlay { shape.strokeBorder(HearthColor.line, lineWidth: 1) }
        .hearthShadow(.floating)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }
}

/// What stands at the end of a menu's row.
enum DropdownMarkKind {
    case none
    /// The row is the one chosen, or the switch it names is on.
    case tick
    /// The row leads to more rows.
    case opens
}

/// One row of a menu: a symbol, a title with a line of detail beneath it, a value, and a tick or a chevron.
struct DropdownRow: View {
    let title: String
    var detail = ""
    var systemImage: String?
    var value = ""
    var mark: DropdownMarkKind = .none
    let action: () -> Void

    /// The column the symbol sits in, so that titles line up whatever the width of their symbols.
    @ScaledMetric(relativeTo: .subheadline) private var symbolWidth: CGFloat = 20
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            HStack(spacing: HearthSpacing.s10) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.hearth(.subheadline))
                        .foregroundStyle(HearthColor.ink)
                        .frame(width: symbolWidth)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: HearthSpacing.s2) {
                    Text(title)
                        .font(.hearth(.subheadline))
                        .foregroundStyle(HearthColor.ink)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(detail)
                        .font(.hearth(.caption))
                        .foregroundStyle(HearthColor.mute)
                        .lineLimit(1)
                        .folded(detail.isEmpty)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(value)
                    .font(.hearth(.subheadline))
                    .foregroundStyle(HearthColor.mute)
                    .lineLimit(1)
                    .folded(value.isEmpty)
                markSymbol
            }
            .padding(.horizontal, HearthSpacing.s10)
            .padding(.vertical, HearthSpacing.s8)
            .contentShape(Rectangle())
            .hoverHighlight(RoundedRectangle(cornerRadius: HearthRadius.row, style: .continuous))
            .opacity(isEnabled ? 1 : 0.4)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, HearthSpacing.s6)
        .accessibilityLabel(title)
        .accessibilityValue(value.isEmpty ? detail : value)
        .accessibilityAddTraits(mark == .tick ? .isSelected : [])
    }

    @ViewBuilder private var markSymbol: some View {
        switch mark {
        case .none:
            EmptyView()
        case .tick:
            Image(systemName: "checkmark")
                .font(.hearth(.footnote).weight(.semibold))
                .foregroundStyle(HearthColor.pine)
                .accessibilityHidden(true)
        case .opens:
            Image(systemName: "chevron.right")
                .font(.hearth(.caption).weight(.semibold))
                .foregroundStyle(HearthColor.mute)
                .accessibilityHidden(true)
        }
    }
}

/// The hairline between two groups of a menu's rows.
struct DropdownDivider: View {
    var body: some View {
        Hairline(axis: .horizontal)
            .padding(.horizontal, HearthSpacing.s12)
            .padding(.vertical, HearthSpacing.s6)
            .accessibilityHidden(true)
    }
}
