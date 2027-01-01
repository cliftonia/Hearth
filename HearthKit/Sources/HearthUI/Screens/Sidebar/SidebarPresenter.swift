import Foundation
import HearthCore
import HearthDomain
import os

/// What the chat list asks of the coordinator, and what it reports having done to a chat.
@MainActor
protocol SidebarPresenterDelegate: AnyObject {
    /// A chat is to be opened: at the given message, where a search found one, and otherwise where it rests.
    func sidebarPresenter(_ presenter: SidebarPresenter, didSelect id: Conversation.ID, at messageID: Message.ID?)
    /// A chat is about to be deleted; whatever is still writing to it must stop first, or its last save would
    /// bring it back.
    func sidebarPresenter(_ presenter: SidebarPresenter, willDelete id: Conversation.ID) async
    func sidebarPresenter(_ presenter: SidebarPresenter, didDelete id: Conversation.ID)
    func sidebarPresenter(_ presenter: SidebarPresenter, didRename id: Conversation.ID, to title: String)
    /// A new chat is wanted: in the given project, or in none.
    func sidebarPresenter(_ presenter: SidebarPresenter, didRequestNewChatIn projectID: Project.ID?)
    func sidebarPresenterDidRequestSettings(_ presenter: SidebarPresenter)
    func sidebarPresenter(_ presenter: SidebarPresenter, didRequestEditing projectID: Project.ID)
    /// A project is to be chosen for the chat.
    func sidebarPresenter(_ presenter: SidebarPresenter, didRequestProjectFor id: Conversation.ID)
    /// The page of scheduled tasks is to be opened.
    func sidebarPresenterDidRequestTasks(_ presenter: SidebarPresenter)
    /// A new project is to be made.
    func sidebarPresenterDidRequestNewProject(_ presenter: SidebarPresenter)
}

/// Lists the projects and the saved chats, searches them, and pins, renames, files, shares and deletes chats.
///
/// What it does with projects is in `SidebarPresenter+Projects`, and with tags in `SidebarPresenter+Tags`.
@MainActor
final class SidebarPresenter {
    let viewModel = SidebarViewModel()
    weak var delegate: (any SidebarPresenterDelegate)?

    let conversationStore: ConversationStore
    let projectStore: ProjectStore
    private let modelStore: ModelStore
    private let settingsStore: SettingsStore
    /// The chat that is open, which belongs to the chat screen; the list only highlights it.
    private let selectedConversationID: @MainActor () -> Conversation.ID
    /// The time, which the chats are sorted into dated groups against.
    private let now: @MainActor () -> Date
    let logger = Logger(for: SidebarPresenter.self)
    /// Whether chats are being synced, in which case deleting one removes it from every device. Set by the coordinator.
    var isSyncOn: @MainActor () -> Bool = { false }
    /// Whether the open chat shows how much of the cloud plan is used, and so whether the foot's ring is shown. Set by
    /// the coordinator, as the two below are.
    var showsCloudUsage: @MainActor () -> Bool = { false }
    /// How full the fullest of the cloud plan's limits is, from 0 to 100; `nil` until the service has answered.
    var cloudUsagePercent: @MainActor () -> Int? = { nil }
    /// Opens the usage sheet.
    var usageAction: @MainActor () -> Void = {}
    /// Opens the sheet that adds and removes the given chat's tags. Set by the coordinator.
    var tagsAction: @MainActor (Conversation.ID) -> Void = { _ in }
    /// Whether the chat list can be seen: not so while an iPhone's drawer is closed, or the list is put away on a
    /// wide screen. Nothing is searched for meanwhile. Set by the coordinator.
    var isOnScreen: @MainActor () -> Bool = { true }
    /// What the chats are searched with. A test puts its own in its place.
    var search = SidebarSearch.live()
    /// The search under way, or the last one made: waiting for the typing to pause, then searching. Typing on
    /// cancels it for another.
    var searchTask: Task<Void, Never>?

    init(
        conversationStore: ConversationStore,
        projectStore: ProjectStore,
        modelStore: ModelStore,
        settingsStore: SettingsStore,
        selectedConversationID: @escaping @MainActor () -> Conversation.ID,
        now: @escaping @MainActor () -> Date
    ) {
        self.now = now
        self.conversationStore = conversationStore
        self.projectStore = projectStore
        self.modelStore = modelStore
        self.settingsStore = settingsStore
        self.selectedConversationID = selectedConversationID
        viewModel.onQueryChange = { [weak self] in self?.searchTyped() }
    }

    // MARK: What the list shows

    /// The chats sorted into dated groups: every chat, or those of the project or with the tag being looked at.
    /// What a search finds is listed in their place (`SidebarPresenter+Search`).
    var groups: [SidebarGroupViewConfiguration] {
        ConversationGrouper().groups(from: listedConversations, in: selectedProject?.id, projects: projectStore.projects, now: now())
    }

    var selectedID: Conversation.ID { selectedConversationID() }

    /// Whether the server answered when the models were last fetched, for the dot on the settings button.
    var status: ServerStatusViewConfiguration {
        let host = settingsStore.settings.ollamaHost
        switch modelStore.reachability {
        case .reachable:
            return ServerStatusViewConfiguration(
                host: host ?? Strings.noServer,
                detail: Strings.connected(modelCount: modelStore.serverModels.count),
                isOnline: true
            )
        case .unreachable:
            return ServerStatusViewConfiguration(host: host ?? Strings.noServer, detail: Strings.notConnected, isOnline: false)
        case .unknown:
            return ServerStatusViewConfiguration(host: host ?? Strings.noServer, detail: Strings.settings, isOnline: false)
        }
    }

    // MARK: Navigation

    /// Opens a chat: at the message a search found in it, if it was chosen from what a search found.
    func selectAction(_ id: Conversation.ID, at messageID: Message.ID? = nil) {
        delegate?.sidebarPresenter(self, didSelect: id, at: messageID)
    }

    /// Starts a chat. While a project's chats are being looked at, the new chat belongs to that project.
    func newChatAction() {
        delegate?.sidebarPresenter(self, didRequestNewChatIn: selectedProject?.id)
    }

    func settingsAction() {
        delegate?.sidebarPresenterDidRequestSettings(self)
    }

    /// Opens the page that lists the scheduled tasks.
    func tasksAction() {
        delegate?.sidebarPresenterDidRequestTasks(self)
    }

    /// The user as the row at the foot of a Mac's chat list shows them.
    var account: AccountRowViewConfiguration {
        AccountRowViewConfiguration(profile: settingsStore.settings.profile)
    }

    /// Puts the cursor in the search field, as Find on the keyboard asks.
    func focusSearchAction() {
        viewModel.searchFocusRequestCount += 1
    }

    // MARK: Changing a chat

    /// Pins a chat to the top of the list, or lets it go back among the others.
    func pinAction(_ row: SidebarRowViewConfiguration) async {
        do {
            try await conversationStore.setPinned(!row.isPinned, for: row.id)
        } catch {
            logger.error("Pinning a conversation failed: \(error.localizedDescription, privacy: .public)")
            viewModel.isShowingSaveFailure = true
        }
    }

    /// Opens the rename alert with the chat's present title in its field.
    func renameAction(_ row: SidebarRowViewConfiguration) {
        viewModel.renamingID = row.id
        viewModel.renameDraft = row.title
        viewModel.isRenaming = true
    }

    /// Closes the rename alert without saving, as when the app locks.
    func cancelRenaming() {
        viewModel.isRenaming = false
    }

    /// Forgets every choice made in the list, as erasing everything does: every chat is listed again, and nothing
    /// is being searched for. The sections folded are the view's to forget, with the rest of what the device keeps.
    func reset() {
        allChatsAction()
        clearTagAction()
        viewModel.query = ""
        viewModel.isSearchOpen = false
    }

    /// Saves the title typed into the rename alert, as `Conversation.renamedTitle(from:)` has it. An empty title
    /// changes nothing.
    func commitRenameAction() async {
        guard let id = viewModel.renamingID, let title = Conversation.renamedTitle(from: viewModel.renameDraft) else {
            return
        }
        viewModel.renamingID = nil
        do {
            try await conversationStore.rename(id, to: title)
            delegate?.sidebarPresenter(self, didRename: id, to: title)
        } catch {
            logger.error("Renaming a conversation failed: \(error.localizedDescription, privacy: .public)")
            viewModel.isShowingSaveFailure = true
        }
    }

    /// The conversation, for sharing as Markdown.
    func export(for id: Conversation.ID) -> ChatExport {
        ChatExport(conversation: conversationStore.conversation(for: id))
    }

    // MARK: Deleting a chat

    /// Asks whether to delete a chat. Nothing is deleted until the answer.
    func requestDeleteAction(_ id: Conversation.ID) {
        viewModel.deletingID = id
    }

    /// What the delete confirmation says beneath its question: that the chat goes from every device when it is
    /// synced, which a private chat never is.
    func deleteDetail(for id: Conversation.ID) -> String {
        let isPrivate = conversationStore.conversation(for: id)?.isPrivate ?? false
        return isSyncOn() && !isPrivate ? Strings.deleteChatSyncedDetail : Strings.deleteChatDetail
    }

    /// Deletes the chat that was asked about, once the user has confirmed.
    func confirmDeleteAction(_ id: Conversation.ID) async {
        viewModel.deletingID = nil
        await deleteAction(id)
    }

    func deleteAction(_ id: Conversation.ID) async {
        await delegate?.sidebarPresenter(self, willDelete: id)
        do {
            try await conversationStore.delete(id)
            delegate?.sidebarPresenter(self, didDelete: id)
        } catch {
            logger.error("Deleting a conversation failed: \(error.localizedDescription, privacy: .public)")
            viewModel.isShowingSaveFailure = true
        }
    }
}
