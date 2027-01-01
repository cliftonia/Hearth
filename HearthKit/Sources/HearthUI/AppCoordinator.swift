import Accessibility
import HearthDomain
import SwiftUI
import UIKit

/// Builds the screens, wires them together and decides where each request leads.
///
/// The app has one coordinator. Each presenter reports to it through a delegate protocol, which it conforms to in
/// `AppCoordinator+Delegates`; it answers by changing the `AppRouter` or by asking another presenter to act. What it does
/// for projects is in `AppCoordinator+Projects`, for the canvas in `AppCoordinator+Canvas`, and for scheduled tasks
/// and background refresh in `AppCoordinator+Tasks`.
@MainActor
public final class AppCoordinator {
    let router: AppRouter
    /// Read by the root view for the chosen theme.
    let settingsStore: SettingsStore
    let chatPresenter: ChatPresenter
    let sidebarPresenter: SidebarPresenter
    let settingsPresenter: SettingsPresenter
    let projectPresenter: ProjectPresenter
    let projectPickerPresenter: ProjectPickerPresenter
    let tagsPresenter: TagsPresenter
    let voicePresenter: VoicePresenter
    let lockPresenter: LockPresenter
    let canvasPresenter: CanvasPresenter
    let tasksPresenter: ScheduledTasksPresenter
    let tourPresenter: TourPresenter
    /// Answers the watch, which talks to the models through this phone.
    let watchRelay: WatchRelay
    /// Decides when to sync with the hub.
    let syncScheduler: SyncScheduler
    let taskStore: TaskStore
    /// Read for the chats whose answers a scheduled task filed.
    let conversationStore: ConversationStore
    let notifications: NotificationProvider
    /// Read by the root view, which hands the sites' icons down to the replies' sources.
    let siteIcons: SiteIconProvider
    /// Read by the root view, which hands it down to the passages of files listed under a reply.
    let citedPassages: CitedPassageReader
    /// Read by the root view, which hands the clipboard down to the Copy buttons that have no presenter.
    let clipboard: Clipboard
    /// Reads the chats for searching by meaning, each time the app comes forward.
    let meaningSearch: MeaningSearchStore
    /// A voice conversation asked for while locked, begun once the owner is in.
    var isVoicePending = false
    /// Settings are to open on the sync page once the task sheet over the chat has gone.
    var opensSyncAfterTaskSheet = false
    private let lockWindowController = LockWindowController()

    public init(dependencies: AppDependencies) {
        let settingsStore = dependencies.settingsStore
        let router = AppRouter(usesSettingsWindow: SettingsWindow.isUsed)
        let lockPresenter = LockPresenter(authentication: dependencies.authentication) { settingsStore.settings.isLockEnabled }
        let chatPresenter = Self.makeChatPresenter(dependencies: dependencies, router: router, lockPresenter: lockPresenter)
        self.router = router
        self.settingsStore = settingsStore
        self.chatPresenter = chatPresenter
        self.sidebarPresenter = SidebarPresenter(
            conversationStore: dependencies.conversationStore,
            projectStore: dependencies.projectStore,
            modelStore: dependencies.modelStore,
            settingsStore: settingsStore,
            selectedConversationID: { chatPresenter.viewModel.conversationID },
            now: dependencies.now
        )
        self.lockPresenter = lockPresenter
        self.canvasPresenter = Self.makeCanvasPresenter(chatPresenter: chatPresenter, clipboard: dependencies.clipboard)
        self.settingsPresenter = Self.makeSettingsPresenter(dependencies: dependencies, chatPresenter: chatPresenter)
        let projectStore = dependencies.projectStore
        let conversationStore = dependencies.conversationStore
        self.projectPresenter = ProjectPresenter(
            projectStore: projectStore, conversationStore: conversationStore, interactor: dependencies.projects, now: dependencies.now
        )
        self.projectPickerPresenter = ProjectPickerPresenter(projectStore: projectStore, conversationStore: conversationStore)
        self.tagsPresenter = TagsPresenter(conversationStore: conversationStore)
        self.voicePresenter = Self.makeVoicePresenter(dependencies: dependencies, chatPresenter: chatPresenter)
        self.tasksPresenter = Self.makeTasksPresenter(dependencies: dependencies)
        self.tourPresenter = Self.makeTourPresenter(dependencies: dependencies, router: router, lockPresenter: lockPresenter)
        self.watchRelay = Self.makeWatchRelay(dependencies: dependencies, chatPresenter: chatPresenter)
        syncScheduler = dependencies.syncScheduler
        taskStore = dependencies.taskStore
        notifications = dependencies.notifications
        siteIcons = dependencies.siteIcons
        citedPassages = .live(projects: dependencies.projectStore)
        clipboard = dependencies.clipboard
        meaningSearch = dependencies.meaningSearch
        self.conversationStore = dependencies.conversationStore
        connect(dependencies)
    }

    /// Connects what the presenters report to the coordinator, sync to the chat, and notification taps.
    private func connect(_ dependencies: AppDependencies) {
        connectDelegates()
        connectSync(dependencies)
        connectMeaningSearch()
        listenForNotificationTaps(dependencies.notifications)
        watchRelay.start()
    }

    /// Lets sync ask the chat whether a chat is being written to, tells the chat of chats another device changed,
    /// and starts syncing once the saved data has been read.
    private func connectSync(_ dependencies: AppDependencies) {
        let chatPresenter = chatPresenter
        let scheduler = syncScheduler
        dependencies.syncHooks.isBusy = { chatPresenter.isWriting($0) }
        let syncStore = dependencies.syncStore
        sidebarPresenter.isSyncOn = { syncStore.settings.isActive }
        projectPresenter.fileStatus = ProjectFileStatus(
            isReading: { [meaningSearch] in meaningSearch.isReadingDocuments },
            readingProgress: { [meaningSearch] in meaningSearch.documentProgress[$0] },
            isSyncOn: { syncStore.settings.isActive },
            isTooLargeToSync: { syncStore.isKeptHere(.project($0)) }
        )
        sidebarPresenter.isOnScreen = { [router] in router.isWide ? router.isSidebarPinned : router.isSidebarOpen }
        sidebarPresenter.showsCloudUsage = { [chatPresenter] in chatPresenter.showsCloudUsage }
        sidebarPresenter.cloudUsagePercent = { [chatPresenter] in chatPresenter.cloudUsageStore.usage?.mostUsedPercent }
        sidebarPresenter.usageAction = { [chatPresenter] in Task { await chatPresenter.usageAction() } }
        dependencies.syncHooks.didApplyRemote = { [meaningSearch] keys in
            let ids = Set(keys.filter { $0.kind == .conversation }.compactMap(\.uuid).map { Conversation.ID($0) })
            guard !ids.isEmpty else {
                return
            }
            Task { await chatPresenter.conversationsChangedRemotely(ids) }
            // Chats another device added, changed or deleted are read for searching by meaning, or let go of.
            meaningSearch.refresh()
        }
        dependencies.syncHooks.didReceiveTaskResults = { [weak self] ids in
            Task { await self?.announceTaskResults(ids) }
        }
        chatPresenter.onStoresLoaded = { [weak self] isComplete in
            Task {
                // Tasks are read before the first sync, so that what arrives is weighed against them. Where not
                // everything saved could be read, nothing is synced until it can be.
                await self?.loadTasks()
                scheduler.appDidLoad(isComplete: isComplete)
                // With the saved chats read, it is known whether this is a new install, which is shown the tour.
                self?.tourPresenter.storesLoadedAction()
                // With the saved chats read, those not yet read for searching by meaning can be.
                self?.meaningSearch.refresh()
            }
        }
    }

    /// Lets the chat list ask for the chats related in meaning to what is searched for, keeps the reading of the
    /// chats for it from asking anything of the server while a reply is being written or before the saved chats
    /// and projects have been read, and has what a turn added read as soon as the turn is over.
    private func connectMeaningSearch() {
        let meaningSearch = meaningSearch
        chatPresenter.onChatsLoaded = { meaningSearch.chatsLoaded() }
        chatPresenter.onProjectsLoaded = { meaningSearch.projectsLoaded() }
        sidebarPresenter.search.related = { await meaningSearch.related(to: $0, in: $1, projectID: $2, excluding: $3) }
        meaningSearch.isReplyStreaming = { [chatPresenter] in chatPresenter.viewModel.isStreaming }
        chatPresenter.onTurnEnded = { meaningSearch.refresh() }
    }

    /// The app has come to the front, stepped back from it, or gone to the background.
    ///
    /// At the front it syncs, if sync is on, and keeps syncing while it stays; in the background the regular syncs
    /// stop and a background refresh is asked for. The lock hides or locks the app at once, before the system
    /// pictures it for the app switcher, and asks the owner to unlock when the app comes forward locked; the lock
    /// window follows the lock as the root view sees it change.
    func sceneAction(_ phase: ScenePhase) async {
        router.isSceneActive = phase == .active
        switch phase {
        case .active:
            syncScheduler.appBecameActive()
            meaningSearch.refresh()
            tourPresenter.presentIfOwedAction()
            // Not waited for: the lock below must not be kept waiting by a provider's answer.
            Task { await chatPresenter.rereadCloudKeysAction() }
        case .background:
            syncScheduler.appBecameInactive()
            BackgroundRefresh.schedule()
            // Not waited for, as above: what was read for searching by meaning is written before the app may be ended.
            Task { await meaningSearch.saveNow() }
        case .inactive:
            break
        @unknown default:
            break
        }
        await lockPresenter.sceneAction(phase)
    }

    /// Opens the chat of each notification the user taps, for as long as the app runs.
    private func listenForNotificationTaps(_ notifications: NotificationProvider) {
        let taps = notifications.taps()
        Task { [weak self] in
            for await id in taps {
                self?.openConversation(id)
            }
        }
    }

    /// Goes straight to a chat, as a tapped notification asks. While the app is locked the chat opens behind the lock.
    private func openConversation(_ id: Conversation.ID) {
        router.closeOverlays()
        Task { await chatPresenter.openNotifiedConversationAction(id) }
    }

    /// Makes the coordinator the delegate of every presenter, so that each can ask it for what leads off its screen.
    private func connectDelegates() {
        chatPresenter.delegate = self
        sidebarPresenter.delegate = self
        settingsPresenter.delegate = self
        projectPresenter.delegate = self
        projectPickerPresenter.delegate = self
        tagsPresenter.delegate = self
        // The tags sheet is asked for from the chat list and from the open chat's menu alike.
        sidebarPresenter.tagsAction = { [weak self] in self?.presentTags(for: $0) }
        chatPresenter.tagsAction = { [weak self] in self?.presentTags(for: $0) }
        voicePresenter.delegate = self
        lockPresenter.delegate = self
        canvasPresenter.delegate = self
        tasksPresenter.delegate = self
        tourPresenter.delegate = self
    }

    /// Follows a link into the app, as a widget sends: `hearth://new` for a fresh chat, `hearth://voice` to talk.
    /// Any other link is ignored.
    public func open(_ url: URL) {
        guard url.scheme?.lowercased() == "hearth" else {
            return
        }
        let destination = url.host()?.lowercased()
        if destination == "new" {
            router.closeOverlays()
            router.isVoicePresented = false
            Task { await chatPresenter.newChatAction() }
        } else if destination == "voice" {
            startVoice()
        }
    }

    /// Takes in what the share sheet left for the app: text and links go into the message being written, and
    /// pictures and files are attached to it. Nothing is sent until the user sends it.
    public func importShared(from inbox: URL) async {
        let shared = await SharedInbox.take(from: inbox)
        guard !shared.isEmpty else {
            return
        }
        router.isSidebarOpen = false
        chatPresenter.receiveSharedAction(shared)
    }

    /// Goes straight to a voice conversation, as a shortcut or the Action button asks.
    public func startVoice() {
        guard !lockPresenter.viewModel.isLocked else {
            isVoicePending = true
            return
        }
        router.closeOverlays()
        router.isVoicePresented = true
    }

    /// The settings sheet has gone, by Close or by a swipe: what was being typed in it is kept.
    func settingsSheetDidDismiss() {
        // A task editor left open on the tasks page goes with the settings, so that it does not come back by itself.
        tasksPresenter.viewModel.isEditorPresented = false
        // A tour open over the settings goes with them.
        router.isSettingsTourPresented = false
        Task { await settingsPresenter.sheetDidDismissAction() }
    }

    /// Raises or removes the lock window to match whether the conversations should be hidden.
    func showLockWindow(colorScheme: ColorScheme?) {
        let lock = lockPresenter.viewModel
        lockWindowController.setCovered(lock.isLocked || lock.isObscured, presenter: lockPresenter, colorScheme: colorScheme)
    }

    /// The root of the app's interface.
    public func start() -> some View {
        RootView(coordinator: self)
    }

    /// The contents of the settings window, on a Mac that shows the settings in a window of their own.
    public func settingsWindow() -> some View {
        SettingsWindowRoot(coordinator: self)
    }
}
