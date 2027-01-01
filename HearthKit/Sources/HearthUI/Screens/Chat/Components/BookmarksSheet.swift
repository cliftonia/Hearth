import HearthDomain
import SwiftUI

/// The bookmarked messages of the open chat, in the order they stand in it: who said each and how it begins.
/// Choosing one closes the sheet and shows the message in the chat. A bookmark is taken away by the button at the
/// end of its row or by a swipe.
struct BookmarksSheet: View {
    let presenter: ChatPresenter

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: Strings.bookmarks) { dismiss() }
            List(presenter.bookmarks) { message in
                row(message)
                    .listRowBackground(HearthColor.paper)
                    .swipeActions {
                        Button(Strings.removeBookmark, systemImage: "bookmark.slash", role: .destructive) { removeAction(message.id) }
                    }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
        .background(HearthColor.paper.ignoresSafeArea())
        .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [.medium, .large])
        .presentationDragIndicator(.visible)
    }

    /// One bookmarked message, and the button that takes its bookmark away.
    private func row(_ message: Message) -> some View {
        let snippet = presenter.bookmarkSnippet(of: message)
        return HStack(spacing: HearthSpacing.s8) {
            SavedItemRow(
                name: message.role == .user ? Strings.exportUser : Strings.brand,
                detail: snippet,
                accessibilityValue: snippet,
                accessibilityHint: Strings.bookmarkShowHint,
                editAction: { presenter.showBookmarkAction(message.id) }
            )
            MessageActionButton(systemImage: "bookmark.slash", label: Strings.removeBookmark) { removeAction(message.id) }
        }
    }

    private func removeAction(_ id: Message.ID) {
        Haptics.play(.light)
        Task { await presenter.toggleBookmarkAction(id) }
    }
}
