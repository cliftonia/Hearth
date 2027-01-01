import HearthDomain
import SwiftUI

// A Mac's chat header: one flat row across the head of the chat with a hairline beneath it, in place of the floating
// buttons. The chat list's button, then the chat's name with its menu and what marks it, and at the far end the
// private switch until the chat begins and Share from then on. A new chat is begun from the chat list.
extension ChatHeader {
    private static let barHeight: CGFloat = 46

    var macBar: some View {
        HStack(spacing: HearthSpacing.s4) {
            IconButton(systemImage: "sidebar.left", label: Strings.sidebarToggle, action: presenter.sidebarAction)
            macTitle
                .frame(maxWidth: .infinity, alignment: .leading)
            macPrivateToggle
                .narrowed(hasBegun)
            Menu {
                shareChoices
            } label: {
                Label(Strings.share, systemImage: "square.and.arrow.up")
                    .font(.hearth(.subheadline))
                    .foregroundStyle(HearthColor.ink)
                    .padding(.horizontal, HearthSpacing.s8)
                    .frame(height: HearthSize.iconButton)
                    .contentShape(Rectangle())
                    .hoverHighlight(RoundedRectangle(cornerRadius: HearthRadius.row, style: .continuous))
            }
            .fixedSize()
            .accessibilityLabel(Strings.share)
            // A file of the chat, asked for here or from the chat's menu, is shared from here.
            .background(shareAnchor)
            .narrowed(!hasBegun)
        }
        .padding(.horizontal, HearthSpacing.s8)
        .frame(height: Self.barHeight)
        .background(HearthColor.paper)
        .overlay(alignment: .bottom) { Hairline(axis: .horizontal) }
        .modifier(RisesIntoTitleBar())
        .animation(.snappy, value: hasBegun)
    }

    /// The chat's name, its menu, and what marks it: that it is private, the project it is in, the persona it was
    /// given, and that a scheduled task filed it. Before the chat begins there is nothing here.
    private var macTitle: some View {
        let conversation = presenter.viewModel.conversation
        let project = presenter.chatProject?.name
        let persona = presenter.chatPersona?.name
        return HStack(spacing: HearthSpacing.s4) {
            Text(conversation.title.isEmpty ? Strings.newChat : conversation.title)
                .font(.hearth(.subheadline))
                .foregroundStyle(HearthColor.ink)
                .lineLimit(1)
                .padding(.leading, HearthSpacing.s8)
                .accessibilityAddTraits(.isHeader)
            Menu {
                chatMenu
            } label: {
                Label(Strings.chatOptions, systemImage: "ellipsis")
                    .labelStyle(.iconOnly)
                    .font(.hearth(.subheadline))
                    .foregroundStyle(HearthColor.mute)
                    .frame(width: HearthSize.iconButton, height: HearthSize.iconButton)
                    .contentShape(Rectangle())
                    .hoverHighlight(Circle())
            }
            .fixedSize()
            .accessibilityLabel(Strings.chatOptions)
            macMark(Strings.privateChat, systemImage: "eye.slash.fill", tint: HearthColor.pine)
                .narrowed(!conversation.isPrivate)
            macMark(project ?? "", systemImage: "folder", tint: HearthColor.mute)
                .accessibilityLabel(Strings.chatInProject(project ?? ""))
                .narrowed(project == nil)
            macMark(persona ?? "", systemImage: PersonaSymbol.name, tint: HearthColor.mute)
                .accessibilityLabel(Strings.chatPersona(persona ?? ""))
                .narrowed(persona == nil)
            macMark(Strings.scheduledTaskMark, systemImage: "clock", tint: HearthColor.mute)
                .narrowed(conversation.taskID == nil)
        }
        .opacity(hasBegun ? 1 : 0)
        .allowsHitTesting(hasBegun)
        .accessibilityHidden(!hasBegun)
    }

    /// A small symbol and a few words beside the chat's name.
    private func macMark(_ title: String, systemImage: String, tint: Color) -> some View {
        Label(title, systemImage: systemImage)
            .font(.hearth(.caption))
            .foregroundStyle(tint)
            .lineLimit(1)
            .padding(.leading, HearthSpacing.s8)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
    }

    /// Makes a chat that has not yet begun private, or ordinary again.
    private var macPrivateToggle: some View {
        let isPrivate = presenter.viewModel.conversation.isPrivate
        let canChange = presenter.isServerConfigured
        return Button(action: presenter.togglePrivateAction) {
            Image(systemName: isPrivate ? "eye.slash.fill" : "eye.slash")
                .font(HearthFont.icon)
                .iconGlyphSize()
                .foregroundStyle(isPrivate ? HearthColor.pine : HearthColor.ink)
                .frame(width: HearthSize.iconButton, height: HearthSize.iconButton)
                .contentShape(Rectangle())
                .hoverHighlight(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Strings.privateChat)
        .accessibilityAddTraits(isPrivate ? .isSelected : [])
        .opacity(canChange ? 1 : 0)
        .allowsHitTesting(canChange)
        .accessibilityHidden(!canChange)
    }
}

private extension View {
    /// Takes the view out of its row, leaving neither it nor its width, while keeping its identity.
    func narrowed(_ isNarrowed: Bool) -> some View {
        opacity(isNarrowed ? 0 : 1)
            .frame(width: isNarrowed ? 0 : nil, alignment: .leading)
            .clipped()
            .allowsHitTesting(!isNarrowed)
            .accessibilityHidden(isNarrowed)
    }
}

/// Lifts a Mac's header into the room the window keeps for its title, which is otherwise left bare above it, so that
/// the header stands level with the window's own buttons. With the chat list put away those buttons stand over the
/// header's leading end, and the header begins clear of them.
private struct RisesIntoTitleBar: ViewModifier {
    /// The width the window's close, minimise and zoom buttons take at its leading edge.
    private static let windowButtonsWidth: CGFloat = 92

    @State private var titleBarHeight: CGFloat = 0
    @State private var leadingEdge: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .padding(.leading, max(0, Self.windowButtonsWidth - leadingEdge))
            .background(HearthColor.paper)
            .padding(.top, -titleBarHeight)
            .onGeometryChange(for: CGFloat.self, of: \.safeAreaInsets.top) { titleBarHeight = $0 }
            .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .global).minX }, action: { leadingEdge = $0 })
    }
}
