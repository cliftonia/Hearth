import Foundation
import HearthDomain

// A chat that has not begun: whether the open one is such a chat, and the project it is to be begun in, as the row
// beneath a Mac's new chat card chooses it.
extension ChatPresenter {
    /// Whether the open chat is waiting for its first message, with a server to send it to.
    var isNewChat: Bool {
        viewModel.conversation.messages.isEmpty && isServerConfigured
    }

    /// The projects a new chat can be begun in, in the order the chat list has them.
    var projectChoices: [ProjectRowViewConfiguration] {
        ConversationGrouper().projects(from: dependencies.projectStore.projects, query: "")
    }

    /// Puts the chat that has not yet begun in a project, or in none, keeping what is being written in it. A chat
    /// that has begun is moved from its menu instead.
    func chooseProjectAction(_ projectID: Project.ID?) async {
        let id = viewModel.conversation.id
        guard viewModel.conversation.messages.isEmpty else {
            return
        }
        do {
            // A chat not yet saved carries the choice in the open copy until its first save.
            if dependencies.conversationStore.conversation(for: id) != nil {
                try await dependencies.conversationStore.setProject(projectID, for: id)
            }
            conversationWasMoved(id, to: projectID)
        } catch {
            logger.error("Choosing a project for the new chat failed: \(error.localizedDescription, privacy: .public)")
            showError(ErrorViewConfiguration(message: Strings.errorChangeFailed, retryActionLabel: nil))
        }
    }
}
