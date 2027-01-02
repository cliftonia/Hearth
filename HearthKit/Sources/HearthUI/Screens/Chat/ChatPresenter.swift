import Foundation
import HearthCore
import HearthDomain
import os

/// What the chat asks of the coordinator: the screens that open over or beside it.
@MainActor
protocol ChatPresenterDelegate: AnyObject {
    func chatPresenterDidRequestSidebar(_ presenter: ChatPresenter)
    func chatPresenterDidRequestVoice(_ presenter: ChatPresenter)
    /// Opens the settings, on the given page or on their main list.
    func chatPresenterDidRequestSettings(_ presenter: ChatPresenter, page: SettingsPageKind?)
    /// A project is to be chosen for the chat.
    func chatPresenter(_ presenter: ChatPresenter, didRequestProjectFor id: Conversation.ID)
    /// A piece of a reply is to be opened in the canvas.
    func chatPresenter(_ presenter: ChatPresenter, didRequestCanvasFor reference: CanvasReference)
    /// A scheduled task is to be made, asking what is being written in the composer.
    func chatPresenter(_ presenter: ChatPresenter, didRequestTaskWith prompt: String)
    /// A new project is to be made.
    func chatPresenterDidRequestNewProject(_ presenter: ChatPresenter)
}

/// Runs the chat screen: sends messages, streams replies, and keeps the open conversation saved.
///
/// The work is spread over extensions by subject: `+Replying`, `+Pictures`, `+Research`, `+Editing`, `+Export`, `+FollowUps`, `+Menu`, `+Greeting`, `+Canvas`,
/// `+Bookmarks`, `+Compare`, `+Learning`, `+Notifications`, `+Personas`, `+Prompts`, `+Summary`, `+Sync`, `+Usage`, `+Versions` and `+Voice`.
@MainActor
final class ChatPresenter {
    /// What the chat is built from: the interactors, the dictation provider and the stores it shares with other screens.
    struct Dependencies {
        var chat: ChatInteractor
        var speech: SpeechInteractor
        var image: ImageInteractor
        var research: ResearchInteractor
        var dictation: DictationProvider
        var notifications: NotificationProvider
        /// Keeps a picture the app made in the photo library.
        var photoLibrary: PhotoLibraryProvider
        var settingsStore: SettingsStore
        var modelStore: ModelStore
        var conversationStore: ConversationStore
        var memoryStore: MemoryStore
        var projectStore: ProjectStore
        /// The saved prompts the composer offers when a slash is typed.
        var promptStore: PromptStore
        /// The personas a new chat can be given.
        var personaStore: PersonaStore
        /// How much of the cloud plan is used, for the ring in the bar.
        var cloudUsageStore: CloudUsageStore
        /// Whether the app is locked, in which case nothing is read aloud.
        var isLocked: @MainActor () -> Bool
        /// Whether the app is in front of the user at this moment, in which case a finished reply needs no notification.
        var isOnScreen: @MainActor () -> Bool
        /// Says something aloud through VoiceOver, such as an error that has just appeared.
        var announce: @MainActor (String) -> Void
        /// Whether VoiceOver is running, in which case a finished reply is announced.
        var isVoiceOverRunning: @MainActor () -> Bool
        /// Whether chats are being synced, in which case deleting one removes it from every device.
        var isSyncOn: @MainActor () -> Bool
        /// The moment: when a chat changed, how long a reply took, and what a saved prompt's `{{date}}` is written from.
        var now: @MainActor () -> Date
        /// Read for a saved prompt's `{{clipboard}}`, and written by Copy.
        var clipboard: Clipboard
        /// Prints and keeps the file a chat is shared as.
        var chatFiles: ChatFileExporter
    }

    let viewModel = ChatViewModel()
    weak var delegate: (any ChatPresenterDelegate)?

    let dependencies: Dependencies
    let logger = Logger(for: ChatPresenter.self)
    let backgroundActivity = BackgroundActivity()
    /// Copies what is dictated into the draft until dictation ends.
    var dictationTask: Task<Void, Never>?
    /// The reply being read aloud, kept so that it can be silenced.
    var speakTask: Task<Void, Never>?
    /// The reply being streamed, kept so that it can be stopped.
    var turnTask: Task<Void, Never>?
    /// Told once the saved chats, projects and memories have been read, which is when sync may begin, and
    /// whether they were read whole: where they were not, sync may not begin.
    var onStoresLoaded: (@MainActor (_ isComplete: Bool) -> Void)?
    /// Told each time the saved chats have been read, and not when they could not be.
    var onChatsLoaded: (@MainActor () -> Void)?
    /// Told each time the saved projects have been read, and not when they could not be.
    var onProjectsLoaded: (@MainActor () -> Void)?
    /// Told once a turn is over and what arrived of its reply is saved, for what waits on a chat having changed.
    var onTurnEnded: (@MainActor () -> Void)?
    /// Opens the sheet that adds and removes the given chat's tags. Set by the coordinator.
    var tagsAction: @MainActor (Conversation.ID) -> Void = { _ in }
    /// The naming of a chat begun by voice, which runs on after its turn and is settled before the chat is deleted.
    var namingTask: Task<Void, Never>?
    /// The last fetch of the models failed, so the banner's retry fetches them again.
    var isModelRefreshOwed = false
    /// What was being written in each chat that was left, kept until it is opened again. Held only while the app runs.
    var composerDrafts: [Conversation.ID: ComposerDraft] = [:]
    /// The chats whose older turns are being summarised, so that each has one summary on its way at most.
    var summaryTasks: [Conversation.ID: Task<Void, Never>] = [:]
    /// The chats being learned from, so that each has one such request on its way at most.
    var learnTasks: [Conversation.ID: Task<Void, Never>] = [:]
    /// The file of the open chat being made to share, kept so that it can be given up when another chat is opened.
    var chatFileTask: Task<Void, Never>?
    /// What goes on once the user agrees to have the chat sent to a cloud model's service.
    var actionAwaitingConsent: (@MainActor () async -> Void)?

    init(dependencies: Dependencies) {
        self.dependencies = dependencies
    }

    // MARK: Shared state

    var settings: ServerSettings { dependencies.settingsStore.settings }
    var models: [ChatModel] { dependencies.modelStore.models }
    /// Whether there is anything to chat with: a chat server, or a cloud provider that is set up.
    var isServerConfigured: Bool { settings.ollamaURL != nil || dependencies.modelStore.cloud.hasProvider }
    /// The models as a picker lists them: the server's own, those it passes on, then each cloud provider's.
    var modelGroups: [ModelGroup] { ModelGrouper.groups(of: models) }
    /// What the user named the custom cloud provider, which its group of models goes by.
    var customProviderName: String? { dependencies.modelStore.cloud.custom?.name }
    var isSearchAvailable: Bool { settings.searchURL != nil }
    var isSpeechAvailable: Bool { settings.speechURL != nil }
    var isPictureAvailable: Bool { settings.imageURL != nil }

    // MARK: Loading

    /// Reads the saved conversations, projects, memories, prompts and personas, then asks the server for its models. Run as the
    /// chat appears.
    func loadAction() async {
        let isComplete = await loadSavedData()
        onStoresLoaded?(isComplete)
        await refreshModelsAction()
    }

    /// Reads the saved conversations, projects, memories, prompts and personas, as the chat appears and before a background sync.
    ///
    /// Each is read on its own: one that cannot be read is logged and left empty, or with what of it was read,
    /// and the others are still read.
    ///
    /// - Returns: Whether everything that syncs was read whole: the chats, the projects and the memories. Where
    ///   it was not, nothing may be synced, since a copy from another device would be weighed against a list
    ///   with things missing from it and could be written over what is still on disk.
    @discardableResult
    func loadSavedData() async -> Bool {
        let stores = dependencies
        // What syncs is read first: the chats, the projects and the memories.
        let synced: [(name: String, load: @MainActor () async throws -> Void)] = [
            ("conversations", { [weak self] in try await stores.conversationStore.load(); self?.onChatsLoaded?() }),
            ("projects", { [weak self] in try await stores.projectStore.load(); self?.onProjectsLoaded?() }),
            ("memories", { try await stores.memoryStore.load() })
        ]
        let others: [(name: String, load: @MainActor () async throws -> Void)] = [
            ("prompts", { try await stores.promptStore.load() }), ("personas", { try await stores.personaStore.load() })
        ]
        var isComplete = true
        for (place, (name, load)) in (synced + others).enumerated() {
            do {
                try await load()
            } catch {
                isComplete = isComplete && place >= synced.count
                logger.error("Loading \(name, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
            }
        }
        return isComplete
    }

    /// Fetches the server's models again, as after the settings change, and settles which one is chosen.
    ///
    /// A model is chosen as soon as the server has answered, without waiting for the cloud providers, one of which
    /// may be slow or not to be reached. A model of the server's taken then only because the wanted one was not yet
    /// listed gives way to the wanted one once the providers have answered.
    func refreshModelsAction() async {
        var standIn: ChatModel?
        do {
            try await dependencies.modelStore.refresh(settings: settings) {
                let before = viewModel.selectedModel
                selectAvailableModel()
                standIn = before == nil ? viewModel.selectedModel : nil
            }
            viewModel.error = noModelsError
            isModelRefreshOwed = false
        } catch ChatError.serverNotConfigured {
            // The empty state invites the user to add a server; no error is shown for it.
        } catch {
            logger.error("Refreshing models failed: \(error.localizedDescription, privacy: .public)")
            isModelRefreshOwed = true
            showError(ErrorViewConfiguration(from: error))
        }
        if let standIn, viewModel.selectedModel == standIn {
            viewModel.selectedModel = fallbackModel(for: viewModel.conversation)
        }
        selectAvailableModel()
    }

    // MARK: Conversation

    /// Stops whatever is under way and clears the screen for a fresh conversation with the same model.
    ///
    /// What was being written in a chat that had not begun stays in the composer: the new chat is, in effect, the
    /// same empty one, and there is no going back to the other for its words.
    ///
    /// - Parameter projectID: The project the new chat belongs to; `nil` for an ordinary chat.
    func newChatAction(in projectID: Project.ID? = nil) async {
        let left = viewModel.conversation
        await show(Conversation(modelID: viewModel.selectedModel?.id, projectID: projectID))
        // A chat left with no model it could use does not leave the new one without: it takes the default.
        selectAvailableModel()
        if left.messages.isEmpty {
            restoreDraft(of: left.id)
        }
    }

    /// Opens a saved conversation, and switches to the model it was held with if that is still listed.
    ///
    /// If it is not, the chat is never left with a cloud provider's model it was not held with, which would send
    /// what was said in it somewhere new: the model chosen stays only if it is the server's, another of the
    /// server's is taken in its place, and with none no model is chosen (`ModelFallbackRule`). The same holds for
    /// a chat that has messages and no model, as one brought in from elsewhere: it was never held with the model
    /// chosen. Only a chat with no model and nothing said in it keeps the one chosen.
    func selectConversationAction(_ id: Conversation.ID) async {
        guard id != viewModel.conversation.id, let conversation = dependencies.conversationStore.conversation(for: id) else {
            return
        }
        await show(conversation)
        if conversation.modelID != nil || !conversation.messages.isEmpty {
            viewModel.selectedModel = fallbackModel(for: conversation)
        }
    }

    /// Stops whatever is under way, clears what belonged to the conversation on screen, and shows the given one.
    ///
    /// What was being written stays with the chat it was written in, and comes back when that chat is opened again.
    private func show(_ conversation: Conversation) async {
        refuseConsentAction()
        await stopAction()
        await stopSpeaking()
        keepDraftOfOpenChat()
        cancelEditAction()
        cancelChatFile()
        viewModel.followUps = []
        viewModel.isResearchMode = false
        viewModel.chatThinkingLevel = nil
        viewModel.conversation = conversation
        // The list of bookmarks was the list of the chat that has left, as was any message still to be scrolled to.
        viewModel.isBookmarksPresented = false
        viewModel.scrollRequestID = nil
        viewModel.memoryNotice = nil
        viewModel.error = nil
        restoreDraft(of: conversation.id)
    }

    // MARK: Composer

    /// Switches model and remembers the choice for the next launch.
    func selectModelAction(_ model: ChatModel) {
        viewModel.selectedModel = model
        do {
            try dependencies.settingsStore.update(settings.updating(defaultModelID: model.id))
        } catch {
            logger.error("Remembering the model failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Puts a message's words on the clipboard.
    func copyAction(_ text: String) {
        dependencies.clipboard.copy(text)
    }

    /// Shows an error above the composer, and has VoiceOver read it, since it appears away from where the user is.
    func showError(_ error: ErrorViewConfiguration) {
        viewModel.error = error
        dependencies.announce(Strings.errorAnnouncement(title: error.title, message: error.message))
    }

    // MARK: Navigation

    func sidebarAction() {
        delegate?.chatPresenterDidRequestSidebar(self)
    }

    /// What is said is sent as messages are, so the user is asked first here too: a voice conversation has no place to ask.
    func voiceAction() {
        if let model = viewModel.selectedModel, asksConsent(for: model, before: { [weak self] in self?.voiceAction() }) {
            return
        }
        delegate?.chatPresenterDidRequestVoice(self)
    }

    func settingsAction() {
        delegate?.chatPresenterDidRequestSettings(self, page: nil)
    }

    func cloudProvidersAction() {
        delegate?.chatPresenterDidRequestSettings(self, page: .cloudProviders)
    }
}
