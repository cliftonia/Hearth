import Foundation
import HearthDomain

// Asking another model for the last reply again, and setting two versions of a reply beside each other.
extension ChatPresenter {
    // MARK: Asking another model

    /// Whether another model may be asked for the given reply: it is the chat's last, written in words by a chat
    /// model, and nothing is being written, edited or drawn at this moment. A report is researched, and a picture is
    /// drawn, by other means than a chat model's reply.
    func canAskAnotherModel(for message: Message) -> Bool {
        !viewModel.isStreaming && viewModel.editingMessageID == nil && !viewModel.isPictureMode && !models.isEmpty
            && message.id == viewModel.conversation.messages.last?.id
            && message.role == .assistant && !message.isPicture && !message.isResearch
    }

    /// Asks the given model the question the last reply answers. Its answer arrives as a new version of that reply,
    /// as trying again does, and the chat goes on with its own model.
    func askAnotherModelAction(_ model: ChatModel) async {
        guard let last = viewModel.conversation.messages.last, canAskAnotherModel(for: last) else {
            return
        }
        await regenerateAction(with: model)
        // The bar asks about the plan after a reply only while the chat's own model is a cloud one.
        if model.isCloud, viewModel.selectedModel?.isCloud != true, cloudUsageStore.hasKey {
            await cloudUsageStore.refresh()
        }
    }

    // MARK: Comparing

    /// Whether two versions of the given reply can be set beside each other: it has two at least, in words, and no
    /// reply is being written.
    func canCompare(_ message: Message) -> Bool {
        !viewModel.isStreaming && message.role == .assistant && message.versionCount > 1 && !message.isPicture
    }

    /// A reply whose versions are being compared, as it now stands in the chat.
    func comparedMessage(_ id: Message.ID) -> Message? {
        viewModel.conversation.messages.first { $0.id == id }
    }

    /// Opens the comparison of the given reply's versions.
    func compareAction(_ id: Message.ID) {
        guard let message = viewModel.conversation.messages.first(where: { $0.id == id }), canCompare(message) else {
            return
        }
        viewModel.comparedMessageID = id
    }

    /// Shows the version at the given place in the chat, as its answer to go on from, and closes the comparison.
    func useComparedVersionAction(_ index: Int) async {
        guard let id = viewModel.comparedMessageID else {
            return
        }
        viewModel.comparedMessageID = nil
        await selectVersionAction(index, of: id)
    }
}
