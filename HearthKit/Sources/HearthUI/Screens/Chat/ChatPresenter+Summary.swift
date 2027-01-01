import Foundation
import HearthDomain

// Summarising the older turns of a long chat once a reply to it has finished.
extension ChatPresenter {
    /// Has the older turns of the open chat summarised if it has grown long, without being waited for: sending
    /// goes on as it would, and the summary is used from whichever request follows its arrival.
    ///
    /// Nothing is begun while a reply is being written, or while this chat is already being summarised; a later
    /// reply tries again.
    func summariseIfLong(model: ChatModel) {
        let conversation = viewModel.conversation
        // The chat's own model says how long the chat may grow; the summary may be written by another.
        guard !viewModel.isStreaming, summaryTasks[conversation.id] == nil, let writer = sideRequestModel(for: model) else {
            return
        }
        summaryTasks[conversation.id] = Task {
            await self.summarise(conversation, model: model, writer: writer)
            self.summaryTasks[conversation.id] = nil
        }
    }

    /// Drops the summaries of the open chat that cover the given message, once what it says has changed, as when a
    /// reply is switched to another attempt at it: those kept on any later message, and one still being asked for.
    /// The chat is then sent whole from the last summary still standing, and the next reply has a fresh one made.
    func dropSummaries(after id: Message.ID) {
        summaryTasks[viewModel.conversation.id]?.cancel()
        let messages = viewModel.conversation.messages
        guard let index = messages.firstIndex(where: { $0.id == id }), messages[(index + 1)...].contains(where: { $0.contextSummary != nil }) else {
            return
        }
        viewModel.conversation = viewModel.conversation.updating(
            messages: messages.enumerated().map { $0.offset > index ? $0.element.summarising(nil) : $0.element }
        )
    }

    /// Gives up every summary still being asked for, and waits out one being written, so that nothing is saved to a
    /// chat after it has been deleted or everything has been erased.
    func settleSummaries() async {
        let tasks = Array(summaryTasks.values)
        tasks.forEach { $0.cancel() }
        for task in tasks {
            await task.value
        }
    }

    /// Asks for the summary and keeps it. A failure is logged and changes nothing.
    private func summarise(_ conversation: Conversation, model: ChatModel, writer: ChatModel) async {
        do {
            let chat = dependencies.chat
            let checkpoint = try await chat.contextCheckpoint(for: conversation.messages, model: model, writer: writer, settings: settings)
            guard let checkpoint else {
                return
            }
            await keep(checkpoint, in: conversation.id)
        } catch {
            logger.error("Summarising the chat failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Writes the summary to the message it belongs on and saves the chat. A summary whose message is no longer
    /// in the chat, as when the user has since edited an earlier one, is dropped.
    private func keep(_ checkpoint: ContextCheckpoint, in id: Conversation.ID) async {
        let isOpen = viewModel.conversation.id == id
        guard !Task.isCancelled, let current = isOpen ? viewModel.conversation : dependencies.conversationStore.conversation(for: id),
              let message = current.messages.first(where: { $0.id == checkpoint.messageID }) else {
            return
        }
        let updated = current.replacing(message.summarising(checkpoint.summary))
        if isOpen {
            viewModel.conversation = updated
        }
        // A reply being written into the open chat saves the chat, summary included, when it ends.
        if !isWriting(id) {
            await save(updated)
        }
    }
}
