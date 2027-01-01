import Foundation
import HearthDomain

// Bookmarking messages of the open chat, listing those bookmarked, and going back to one of them.
extension ChatPresenter {
    /// The bookmarked messages of the thread on screen, in its order. Those in a version of the chat that was set
    /// aside keep their bookmarks, and are listed again once their version is shown.
    var bookmarks: [Message] {
        viewModel.conversation.messages.filter(\.isBookmarked)
    }

    /// Bookmarks a message of the thread on screen, or takes its bookmark away, and saves the chat. Taking the last
    /// one away closes the list, which has nothing left to show.
    func toggleBookmarkAction(_ id: Message.ID) async {
        guard let message = viewModel.conversation.messages.first(where: { $0.id == id }) else {
            return
        }
        viewModel.conversation = viewModel.conversation.replacing(message.bookmarked(at: message.isBookmarked ? nil : dependencies.now()))
        closeBookmarksIfEmpty()
        // A reply on its way is saved, with the rest of the chat as it then stands, when its turn ends.
        if !viewModel.isStreaming {
            await save(viewModel.conversation)
        }
    }

    /// Closes the list once the thread on screen has no bookmark left to show in it: the last was taken away, here
    /// or on another device, or another chat or version took the thread's place.
    func closeBookmarksIfEmpty() {
        if bookmarks.isEmpty {
            viewModel.isBookmarksPresented = false
        }
    }

    /// What the list shows of a bookmarked message: its words on one line without Markdown's marks, so that the
    /// two lines shown are its first words and not its first two paragraphs, or, for one sent without words, what
    /// it holds in their place.
    func bookmarkSnippet(of message: Message) -> String {
        guard message.text.isEmpty else {
            return MarkdownPlainText.plain(String(message.text.prefix(2_000))).collapsingWhitespace
        }
        return message.imagesJPEG.isEmpty ? (message.documents.first?.name ?? "") : Strings.picture
    }

    /// Opens the list of the chat's bookmarked messages, from the chat's menu.
    func bookmarksAction() {
        guard !bookmarks.isEmpty else {
            return
        }
        viewModel.isBookmarksPresented = true
    }

    /// Closes the list and goes to the given message, as any jump to a message does (`ChatPresenter+Jump`).
    func showBookmarkAction(_ id: Message.ID) {
        viewModel.isBookmarksPresented = false
        jumpAction(to: id)
    }
}
