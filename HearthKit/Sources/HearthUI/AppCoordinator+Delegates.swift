import HearthDomain
import SwiftUI

// How the coordinator answers each presenter's requests: by changing the `AppRouter`, or by asking another
// presenter to act. Projects, the canvas and scheduled tasks answer in their own extensions.

// MARK: - ChatPresenterDelegate

extension AppCoordinator: ChatPresenterDelegate {
    /// A chat that has not begun is put in the project once it is made, and the chat list stays as it was. One that
    /// has begun is left where it is, and the list opens the new project.
    func chatPresenterDidRequestNewProject(_ presenter: ChatPresenter) {
        projectPresenter.begin(adopting: presenter.isNewChat ? presenter.viewModel.conversation.id : nil)
        router.projectSheet = .editor
    }

    /// A narrow screen opens the drawer; a wide one shows the chats beside the chat or puts them away.
    func chatPresenterDidRequestSidebar(_ presenter: ChatPresenter) {
        if router.isWide {
            guard !closeCanvasForSidebar() else {
                return
            }
            router.isSidebarPinned.toggle()
        } else {
            router.isSidebarOpen = true
        }
    }

    func chatPresenterDidRequestVoice(_ presenter: ChatPresenter) {
        router.isVoicePresented = true
    }

    func chatPresenterDidRequestSettings(_ presenter: ChatPresenter, page: SettingsPageKind?) {
        if let page {
            settingsPresenter.showPage(page)
        }
        router.isSettingsPresented = true
    }

    func chatPresenter(_ presenter: ChatPresenter, didRequestProjectFor id: Conversation.ID) {
        presentProjectPicker(for: id)
    }

    func chatPresenter(_ presenter: ChatPresenter, didRequestCanvasFor reference: CanvasReference) {
        openCanvas(reference)
    }

    func chatPresenter(_ presenter: ChatPresenter, didRequestTaskWith prompt: String) {
        presentTaskSheet(prompt: prompt)
    }
}

// MARK: - SidebarPresenterDelegate

extension AppCoordinator: SidebarPresenterDelegate {
    func sidebarPresenter(_ presenter: SidebarPresenter, didSelect id: Conversation.ID, at messageID: Message.ID?) {
        router.isSidebarOpen = false
        Task { await chatPresenter.openAction(id, at: messageID) }
    }

    /// A reply still being written to the open chat is stopped before the chat is deleted, as its last act is to
    /// save the chat. Whatever is being learned from the chat is given up, open or not, so that nothing is
    /// remembered from a chat that is gone.
    func sidebarPresenter(_ presenter: SidebarPresenter, willDelete id: Conversation.ID) async {
        if chatPresenter.viewModel.conversation.id == id {
            await chatPresenter.stopAction()
            await chatPresenter.settleNaming()
        }
        await chatPresenter.cancelLearning(for: id)
    }

    /// Deleting the open chat leaves nothing to show, so a new one takes its place.
    func sidebarPresenter(_ presenter: SidebarPresenter, didDelete id: Conversation.ID) {
        guard chatPresenter.viewModel.conversation.id == id else {
            return
        }
        Task { await chatPresenter.newChatAction() }
    }

    func sidebarPresenter(_ presenter: SidebarPresenter, didRename id: Conversation.ID, to title: String) {
        chatPresenter.conversationWasRenamed(id, to: title)
    }

    func sidebarPresenter(_ presenter: SidebarPresenter, didRequestNewChatIn projectID: Project.ID?) {
        router.isSidebarOpen = false
        Task { await chatPresenter.newChatAction(in: projectID) }
    }

    func sidebarPresenter(_ presenter: SidebarPresenter, didRequestEditing projectID: Project.ID) {
        projectPresenter.begin(editing: projectID)
        router.projectSheet = .editor
    }

    func sidebarPresenter(_ presenter: SidebarPresenter, didRequestProjectFor id: Conversation.ID) {
        presentProjectPicker(for: id)
    }

    func sidebarPresenterDidRequestSettings(_ presenter: SidebarPresenter) {
        router.isSettingsPresented = true
    }

    /// The settings open on the page of scheduled tasks; a settings window already open comes forward and turns to it.
    func sidebarPresenterDidRequestTasks(_ presenter: SidebarPresenter) {
        router.isSidebarOpen = false
        settingsPresenter.showPage(.tasks)
        if router.usesSettingsWindow, router.isSettingsWindowShown {
            SettingsWindow.bringToFront()
        }
        router.isSettingsPresented = true
    }

    func sidebarPresenterDidRequestNewProject(_ presenter: SidebarPresenter) {
        projectPresenter.begin()
        router.projectSheet = .editor
    }
}

// MARK: - SettingsPresenterDelegate

extension AppCoordinator: SettingsPresenterDelegate {
    func settingsPresenterDidFinish(_ presenter: SettingsPresenter) {
        router.isSettingsPresented = false
    }

    /// Another chat server may offer other models, so they are fetched afresh.
    func settingsPresenterDidChangeChatServer(_ presenter: SettingsPresenter) {
        Task { await chatPresenter.refreshModelsAction() }
    }

    /// The tour opens over the settings, sheet or window, from its first page.
    func settingsPresenterDidRequestTour(_ presenter: SettingsPresenter) {
        tourPresenter.begin()
        router.isSettingsTourPresented = true
    }

    /// With everything erased the app goes back to how it first opened: no sheet, every chat list choice
    /// forgotten, an empty chat, and the models of the server it was built to start with.
    func settingsPresenterDidErase(_ presenter: SettingsPresenter) {
        router.isSettingsPresented = false
        router.isSidebarOpen = false
        router.isSidebarPinned = true
        router.forgetSidebarFolds()
        sidebarPresenter.reset()
        Task { await chatPresenter.resetAction() }
    }
}

// MARK: - VoicePresenterDelegate

extension AppCoordinator: VoicePresenterDelegate {
    func voicePresenterDidFinish(_ presenter: VoicePresenter) {
        router.isVoicePresented = false
    }
}

// MARK: - LockPresenterDelegate

extension AppCoordinator: LockPresenterDelegate {
    /// A locked app shows nothing, says nothing and listens to nothing: sheets close and voice and speech stop.
    func lockPresenterDidLock(_ presenter: LockPresenter) {
        let wasInVoice = router.isVoicePresented
        router.isSettingsPresented = false
        router.closeTour()
        router.projectSheet = nil
        router.taskSheet = nil
        router.isVoicePresented = false
        router.isSidebarOpen = false
        router.isCanvasOpen = false
        sidebarPresenter.cancelRenaming()
        Task {
            if wasInVoice {
                await voicePresenter.endAction()
            }
            await chatPresenter.stopSpeaking()
            await chatPresenter.stopDictation()
        }
    }

    /// Begins the voice conversation that was asked for while the app was locked, if there was one.
    func lockPresenterDidUnlock(_ presenter: LockPresenter) {
        if isVoicePending {
            isVoicePending = false
            startVoice()
        }
        tourPresenter.presentIfOwedAction()
    }
}
