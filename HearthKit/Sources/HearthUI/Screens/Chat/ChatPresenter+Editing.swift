import Foundation
import HearthDomain

// Attaching files, and editing a message that was already sent.
extension ChatPresenter {
    /// Attaches the files that could be read, and says so if some could not.
    func addDocumentsAction(_ documents: [AttachedDocument], unreadableCount: Int) {
        viewModel.pendingDocuments.append(contentsOf: documents)
        if unreadableCount > 0 {
            showError(ErrorViewConfiguration(title: Strings.attach, message: Strings.filesUnreadable, retryActionLabel: nil))
        }
    }

    /// Puts what was shared from another app into the message being written.
    func receiveSharedAction(_ shared: SharedContent) {
        refuseConsentAction()
        viewModel.draft = [viewModel.draft, shared.text].filter { !$0.isEmpty }.joined(separator: "\n")
        addImagesAction(shared.imagesJPEG)
        addDocumentsAction(shared.documents, unreadableCount: shared.unreadableCount)
    }

    func removeDocumentAction(_ id: AttachedDocument.ID) {
        viewModel.pendingDocuments.removeAll { $0.id == id }
    }

    /// Puts a sent message back in the composer. Sending it takes the place of that message and everything after
    /// it, which are kept as another version of the chat.
    func editAction(_ id: Message.ID) {
        guard !viewModel.isStreaming, let message = viewModel.conversation.messages.first(where: { $0.id == id }), message.role == .user else {
            return
        }
        viewModel.editingMessageID = id
        viewModel.draft = message.text
        viewModel.pendingImagesJPEG = message.imagesJPEG
        viewModel.pendingDocuments = message.documents
    }

    /// Leaves the sent message as it was and empties the composer.
    func cancelEditAction() {
        viewModel.editingMessageID = nil
        viewModel.draft = ""
        viewModel.pendingImagesJPEG = []
        viewModel.pendingDocuments = []
    }

    /// Sets aside the message being edited, and all that followed it, as another version of the chat, ahead of the
    /// edited one being sent.
    func setAsideEditedMessages() {
        guard let id = viewModel.editingMessageID else {
            return
        }
        viewModel.editingMessageID = nil
        viewModel.conversation = ThreadVersions.settingAside(from: id, in: viewModel.conversation)
    }

    /// Keeps the open conversation in step when it is renamed from the drawer.
    func conversationWasRenamed(_ id: Conversation.ID, to title: String) {
        guard viewModel.conversation.id == id else {
            return
        }
        viewModel.conversation = viewModel.conversation.updating(title: title)
    }
}
