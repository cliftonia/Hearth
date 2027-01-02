import HearthDomain

// Where the project sheets lead: making and editing a project, filing a chat in one, and tagging a chat.
extension AppCoordinator {
    /// Opens the sheet that chooses a project for a chat, whether it was asked for from the chat list or from the
    /// open chat's menu.
    func presentProjectPicker(for id: Conversation.ID) {
        // The open chat may not have been saved yet, in which case only its own copy knows its project.
        let open = chatPresenter.viewModel.conversation
        projectPickerPresenter.begin(for: id, unsavedProjectID: open.id == id ? open.projectID : nil)
        router.projectSheet = .picker
    }
}

// MARK: - TagsPresenterDelegate

extension AppCoordinator: TagsPresenterDelegate {
    /// Opens the sheet that tags a chat, whether it was asked for from the chat list or from the open chat's menu.
    func presentTags(for id: Conversation.ID) {
        tagsPresenter.begin(for: id)
        router.projectSheet = .tags
    }

    func tagsPresenterDidFinish(_ presenter: TagsPresenter) {
        // Whatever else has come up since the sheet asked to close stays up.
        if router.projectSheet == .tags {
            router.projectSheet = nil
        }
    }

    func tagsPresenterDidFailAfterDismissal(_ presenter: TagsPresenter) {
        // The sheet as it was left, with what was typed and the word that it was not saved. It never takes the
        // place of another that has come up since.
        if router.projectSheet == nil {
            router.projectSheet = .tags
        }
    }
}

// MARK: - ProjectPickerPresenterDelegate

extension AppCoordinator: ProjectPickerPresenterDelegate {
    func projectPickerPresenter(_ presenter: ProjectPickerPresenter, didMove id: Conversation.ID, to projectID: Project.ID?) {
        chatPresenter.conversationWasMoved(id, to: projectID)
        router.projectSheet = nil
    }

    /// The picker gives way to the sheet that makes a project, which puts the chat in it once it is made.
    func projectPickerPresenter(_ presenter: ProjectPickerPresenter, didRequestNewProjectFor id: Conversation.ID) {
        projectPresenter.begin(adopting: id)
        router.projectSheet = .editor
    }

    func projectPickerPresenterDidCancel(_ presenter: ProjectPickerPresenter) {
        router.projectSheet = nil
    }
}

// MARK: - ProjectPresenterDelegate

extension AppCoordinator: ProjectPresenterDelegate {
    func projectPresenter(_ presenter: ProjectPresenter, didFinishWith outcome: ProjectOutcomeKind) {
        router.projectSheet = nil
        switch outcome {
        case .cancelled, .updated:
            break
        case .created(let id, let adopted):
            if let adopted {
                // Made for a chat: the chat is told where it now belongs, and the list stays as it was.
                chatPresenter.conversationWasMoved(adopted, to: id)
            } else {
                // Made from the chat list, or from a chat that has begun: the list opens the new project, ready for its first chat.
                sidebarPresenter.selectProjectAction(id)
            }
        case .deleted(let id):
            // Its chats are back among all the others, so the list goes back to showing them all.
            sidebarPresenter.projectWasDeleted(id)
        }
    }
}
