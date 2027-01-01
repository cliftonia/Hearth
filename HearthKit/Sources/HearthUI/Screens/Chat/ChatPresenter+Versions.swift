import Foundation
import HearthDomain

// Stepping between versions: those of the chat that editing a message leaves behind (`ThreadVersions`), and the
// attempts at one reply that asking again leaves behind (`Message+Versions`).
extension ChatPresenter {
    /// Whether another version may be shown at this moment: not while a reply is being written, nor while a sent
    /// message is back in the composer.
    var canSwitchVersion: Bool {
        !viewModel.isStreaming && viewModel.editingMessageID == nil
    }

    /// Where a message stands among the versions at its point, counting from zero; `nil` when it is the only one.
    func versionPlace(of id: Message.ID) -> (index: Int, count: Int)? {
        guard let place = ThreadVersions.versions(of: id, in: viewModel.conversation), place.count > 1 else {
            return nil
        }
        return place
    }

    /// Shows the version before or after the one the message belongs to, and saves the chat as it now stands.
    /// The version left is kept, to be stepped back to.
    ///
    /// - Parameter offset: How many versions on: one for the next, minus one for the one before.
    func switchVersionAction(at id: Message.ID, by offset: Int) async {
        guard canSwitchVersion else {
            return
        }
        let switched = ThreadVersions.switching(at: id, by: offset, in: viewModel.conversation)
        guard switched != viewModel.conversation else {
            return
        }
        // The notice belonged to the messages that have left.
        viewModel.memoryNotice = nil
        await showSwitched(switched)
    }

    // MARK: The attempts at one reply

    /// Shows the attempt at a reply the given number of places on from the one shown, as the arrows under a reply
    /// that was asked for more than once do: one for the next, minus one for the one before.
    func stepReplyVersionAction(of id: Message.ID, by offset: Int) async {
        guard let message = viewModel.conversation.messages.first(where: { $0.id == id }) else {
            return
        }
        await selectVersionAction(message.versionIndex + offset, of: id)
    }

    /// Shows another version of a reply that was asked for more than once, as stepping between its versions and
    /// "Use this answer" in the comparison both do. A summary that covered the reply is dropped with it.
    func selectVersionAction(_ index: Int, of id: Message.ID) async {
        guard !viewModel.isStreaming, let message = viewModel.conversation.messages.first(where: { $0.id == id }) else {
            return
        }
        await stopSpeaking()
        dropSummaries(after: id)
        await showSwitched(viewModel.conversation.replacing(message.showingVersion(index)))
    }

    // MARK: What both kinds of version share

    /// Puts the chat on screen with other messages shown in place of some that were, and saves it as it now
    /// stands. The suggested questions belonged to the messages that have left, and so may the reply being read.
    private func showSwitched(_ switched: Conversation) async {
        viewModel.followUps = []
        viewModel.conversation = switched
        if let speaking = viewModel.speakingMessageID, !switched.messages.contains(where: { $0.id == speaking }) {
            await stopSpeaking()
        }
        await save(viewModel.conversation.id == switched.id ? viewModel.conversation : switched)
    }
}
