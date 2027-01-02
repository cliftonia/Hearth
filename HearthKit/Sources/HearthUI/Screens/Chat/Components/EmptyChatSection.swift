import SwiftUI

/// What an empty chat shows: an invitation to talk, or, with nothing to chat with, the ways to set something up: a
/// server of the user's own, or a key for a cloud provider, either of which is enough.
///
/// On a Mac the mark and the words share one line.
struct EmptyChatSection: View {
    /// The mark's side above the words.
    private static let markSide: CGFloat = 40
    /// The mark's side on the words' own line, as a Mac sets it.
    private static let inlineMarkSide: CGFloat = 36

    let isServerConfigured: Bool
    /// The short line that invites a message, chosen afresh for each new chat.
    let greeting: String
    let isPrivate: Bool
    let settingsAction: () -> Void
    let cloudProvidersAction: () -> Void

    var body: some View {
        // With little room, as above a keyboard on a short screen, it sheds the mark and then the detail rather than
        // pushing the composer off the screen.
        ViewThatFits(in: .vertical) {
            content(hasMark: true, hasDetail: true, padding: HearthSpacing.s32)
            content(hasMark: false, hasDetail: true, padding: HearthSpacing.s16)
            content(hasMark: false, hasDetail: false, padding: HearthSpacing.s8)
        }
    }

    private func content(hasMark: Bool, hasDetail: Bool, padding: CGFloat) -> some View {
        // On a Mac the mark stands before the words, on their line; elsewhere above them.
        let line = MacWindow.isUsed
            ? AnyLayout(HStackLayout(alignment: .center, spacing: HearthSpacing.s14))
            : AnyLayout(VStackLayout(spacing: HearthSpacing.s16))
        return VStack(spacing: HearthSpacing.s16) {
            line {
                if hasMark {
                    HearthMark(sideLength: MacWindow.isUsed ? Self.inlineMarkSide : Self.markSide)
                }
                Text(isServerConfigured ? greeting : Strings.connectTitle)
                    .font(HearthFont.display)
                    .foregroundStyle(HearthColor.ink)
                    .multilineTextAlignment(MacWindow.isUsed ? .leading : .center)
            }
            // The note keeps its place when hidden, so the title does not jump as a chat is made private.
            if isServerConfigured, hasDetail {
                Text(Strings.privateChatNote)
                    .font(.hearth(.footnote))
                    .foregroundStyle(HearthColor.mute)
                    .multilineTextAlignment(.center)
                    .opacity(isPrivate ? 1 : 0)
                    .accessibilityHidden(!isPrivate)
            }
            if !isServerConfigured {
                if hasDetail {
                    Text(Strings.connectMessage)
                        .font(.hearth(.subheadline))
                        .foregroundStyle(HearthColor.mute)
                        .multilineTextAlignment(.center)
                }
                Button(Strings.openSettings, action: settingsAction)
                    .font(.hearth(.subheadline).weight(.semibold))
                    .foregroundStyle(HearthColor.onPine)
                    .padding(.horizontal, HearthSpacing.s18)
                    .padding(.vertical, HearthSpacing.s10)
                    .background(HearthColor.pine, in: Capsule())
                    .buttonStyle(.plain)
                    .accessibilityLabel(Strings.openSettings)
                Button(Strings.connectCloud, action: cloudProvidersAction)
                    .font(.hearth(.subheadline).weight(.medium))
                    .foregroundStyle(HearthColor.pine)
                    .frame(minHeight: HearthSize.minimumHitTarget)
                    .contentShape(Rectangle())
                    .buttonStyle(.plain)
                    .accessibilityLabel(Strings.connectCloud)
            }
        }
        .padding(padding)
    }
}
