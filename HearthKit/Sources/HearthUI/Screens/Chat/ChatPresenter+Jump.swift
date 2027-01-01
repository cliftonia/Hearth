import Foundation
import HearthDomain

// Going to one message of a chat: the one request that a bookmark and a search across the chats both make, which
// the conversation carries out by scrolling to the message and marking it for a moment (`MessageJump`).
extension ChatPresenter {
    /// Asks the conversation to scroll to a message of the thread on screen, which it does once. A message that is
    /// not in that thread, because it was deleted or belongs to a version that was set aside, is not asked for.
    func jumpAction(to id: Message.ID) {
        guard viewModel.conversation.messages.contains(where: { $0.id == id }) else {
            return
        }
        viewModel.scrollRequestID = id
    }

    /// Hands the message the conversation was asked to scroll to over to it, so that it is scrolled to once only.
    func takeScrollRequest() -> Message.ID? {
        defer { viewModel.scrollRequestID = nil }
        return viewModel.scrollRequestID
    }

    /// Opens a saved chat, at one of its messages if one is given, as a search that found the message asks. A chat
    /// that has gone meanwhile is not opened, and a message that has gone from it leaves the chat where it rests.
    func openAction(_ id: Conversation.ID, at messageID: Message.ID?) async {
        await selectConversationAction(id)
        guard let messageID, viewModel.conversation.id == id else {
            return
        }
        jumpAction(to: messageID)
    }
}
