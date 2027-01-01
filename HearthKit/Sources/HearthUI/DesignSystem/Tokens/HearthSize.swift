import SwiftUI

/// The sizes of controls and the widths that shape the layout.
enum HearthSize {
    // MARK: Lines

    /// The width of a border or divider.
    static let hairline: CGFloat = 1

    // MARK: Controls

    /// The least a control may be touched across on each side, however small it is drawn. See `minimumHitTarget()`.
    static let minimumHitTarget: CGFloat = 44

    /// The side of an `IconButton`, and of anything that must line up with one.
    static let iconButton: CGFloat = 40
    /// The side of a `GlassCircleButton`: the lone buttons at the top of the chat, each in its own bubble of glass.
    static let glassButton: CGFloat = 44
    /// The outlined buttons in the composer: attach and dictate.
    static let composerControl = CGSize(width: 36, height: 36)
    /// A switch in the composer's row of options.
    static let optionChip = CGSize(width: 38, height: 32)
    /// The diameter of the composer's send button.
    static let sendButton: CGFloat = 34
    /// A button in the row under a reply: copy, share, read aloud, try again.
    static let messageAction = CGSize(width: 34, height: 30)
    /// The buttons floating over the end of the chat list.
    static let floatingButton: CGFloat = 48
    /// The round buttons of a voice conversation.
    static let voiceButton: CGFloat = 60
    /// A dot that reports a state: the server's reach, or a reply being written.
    static let statusDot: CGFloat = 10
    /// The ring in the chat's bar that shows how much of the cloud plan is used, inside its button.
    static let usageRing: CGFloat = 30
    /// The tallest a list in a menu grows before it scrolls.
    static let dropdownList: CGFloat = 320
    /// The width of that ring's line.
    static let usageRingLine: CGFloat = 3
    /// The bar that shows how full one of the cloud plan's limits is.
    static let usageBar: CGFloat = 8
    /// The small ring at the foot of a Mac's chat list that shows the same, and the width of its line.
    static let usageRingSmall: CGFloat = 16
    static let usageRingSmallLine: CGFloat = 2
    /// The small bar beside the model's name on a Mac that shows the same at a glance.
    static let usagePill = CGSize(width: 28, height: 10)

    // MARK: Layout

    /// The widest a line of chat grows, so that it stays readable on a large screen.
    static let readingWidth: CGFloat = 780
    /// The chat list when it sits beside the chat on a wide screen.
    static let sidebarWidth: CGFloat = 320
    /// The widest the drawer of chats opens on a narrow screen.
    static let drawerMaximumWidth: CGFloat = 340
    /// The least width at which two versions of a reply are compared side by side; narrower, one goes above the other.
    static let compareColumnsWidth: CGFloat = 520
    /// How far beyond its own head and foot the conversation may draw, to pass beneath the header, the composer and
    /// the edges of the screen.
    static let scrollUnderReach: CGFloat = 200
}

extension View {
    /// A fixed frame of a size taken from `HearthSize`.
    func frame(size: CGSize) -> some View {
        frame(width: size.width, height: size.height)
    }
}
