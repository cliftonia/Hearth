import Foundation
import HearthCore
import HearthDomain
import os

/// Everything the screens are built from: the interactors, the providers and the stores they share.
@MainActor
public struct AppDependencies {
    let chat: ChatInteractor
    let speech: SpeechInteractor
    let image: ImageInteractor
    let research: ResearchInteractor
    let dictation: DictationProvider
    let camera: CameraProvider
    let authentication: AuthenticationProvider
    let notifications: NotificationProvider
    let photoLibrary: PhotoLibraryProvider
    /// The small pictures web sites show for themselves, drawn beside a reply's sources.
    let siteIcons: SiteIconProvider
    /// Lists the models at a server address, for testing a connection without touching the model store.
    let fetchModels: @Sendable (URL) async throws -> [ChatModel]
    let settingsStore: SettingsStore
    let modelStore: ModelStore
    let conversationStore: ConversationStore
    let memoryStore: MemoryStore
    let projectStore: ProjectStore
    /// The prompts the user saved to write again, kept on this device only.
    let promptStore: PromptStore
    /// The personas the user saved to give a chat in one tap, kept on this device only.
    let personaStore: PersonaStore
    /// This device's copy of the scheduled tasks, which the hub runs.
    let taskStore: TaskStore
    let projects: ProjectInteractor
    let profileStore: ProfileStore
    let eraser: EraseInteractor
    /// Brings in the chats of another app's export.
    let chatImport: ChatImportInteractor
    let syncStore: SyncStore
    let sync: SyncInteractor
    let syncScheduler: SyncScheduler
    /// Filled in by the coordinator once the chat exists.
    let syncHooks: SyncHooks
    /// How much of the cloud plan is used, as the service that hosts cloud models tells it.
    let cloudUsageStore: CloudUsageStore
    /// Searching the chats by what they mean, from an index kept on this device.
    let meaningSearch: MeaningSearchStore
    /// The line to the watch, and the recogniser that turns what its wearer said into words.
    let watchLink: WatchLinkProvider
    let recordingTranscription: RecordingTranscriptionProvider
    /// Whether the welcome tour was seen, and what the launch arguments ask of it.
    let tourStore: TourStore
    let tourLaunch: TourLaunchKind
    /// The moment, for the presenters that stamp or time what they do.
    let now: @Sendable () -> Date
    /// The clipboard the screens read and write.
    let clipboard: Clipboard

    /// The real thing, talking to the servers and the device. The defaults seed the settings on first launch.
    public static func live(defaults: AppDefaults) -> AppDependencies {
        let sources = AppSources.make(defaults: defaults)
        return assemble(sources: sources, stores: Stores(sources: sources))
    }

    /// The stores of everything kept on the device, each over the source it reads and writes.
    @MainActor
    private struct Stores {
        let conversations: ConversationStore
        let projects: ProjectStore
        let memories: MemoryStore
        let tasks: TaskStore
        let prompts: PromptStore
        let personas: PersonaStore
        let profile: ProfileStore
        let settings: SettingsStore
        let sync: SyncStore
        let cloudUsage: CloudUsageStore
        let cloudProviders: CloudProviderStore
        let meaningSearch: MeaningSearchStore

        init(sources: AppSources) {
            conversations = ConversationStore(provider: sources.conversations)
            projects = ProjectStore(provider: sources.projects, documents: sources.projectDocuments)
            memories = MemoryStore(provider: sources.memories)
            tasks = TaskStore(provider: sources.tasks)
            prompts = PromptStore(provider: sources.prompts)
            personas = PersonaStore(provider: sources.personas)
            profile = ProfileStore(provider: .live())
            settings = SettingsStore.live(defaults: sources.settings)
            sync = SyncStore(provider: sources.syncStore, defaultHubAddress: sources.hubAddress)
            cloudUsage = CloudUsageStore(provider: sources.cloudUsage)
            cloudProviders = CloudProviderStore(provider: sources.cloudProviders)
            meaningSearch = MeaningSearchStore(provider: .live(), settingsStore: settings, conversationStore: conversations)
            // The settings are read as their store is made: the chat server's address as saved is the one acted on.
            meaningSearch.settingsLoaded()
            // The projects' reference files are read for searching by meaning too, and let go of as they are removed.
            meaningSearch.documents = MeaningSearchStore.Documents(of: projects)
            projects.onDocumentsChange = { [meaningSearch] in meaningSearch.documentsChanged(removed: $0) }
        }
    }

    /// Builds what works over the stores, and hands the lot to the screens.
    private static func assemble(sources: AppSources, stores: Stores) -> AppDependencies {
        let chatProvider = sources.chat
        let now: @Sendable () -> Date = { Date() }
        let notifications = NotificationProvider.live()
        let syncHooks = SyncHooks()
        let synchronisation = makeSync(stores: stores, provider: sources.sync, hooks: syncHooks)
        let siteIcons = makeSiteIcons(settingsStore: stores.settings)
        return AppDependencies(
            chat: ChatInteractor(chat: chatProvider, search: .live(), files: .live(projects: stores.projects, meaningSearch: stores.meaningSearch)),
            speech: makeSpeech(),
            image: ImageInteractor(provider: .live()),
            research: ResearchInteractor(chat: chatProvider, search: .live()),
            dictation: makeDictation(),
            camera: makeCamera(),
            authentication: .live(),
            notifications: notifications,
            photoLibrary: .live(),
            siteIcons: siteIcons,
            fetchModels: chatProvider.fetchModels,
            settingsStore: stores.settings,
            modelStore: ModelStore(fetchModels: chatProvider.fetchModels, cloud: stores.cloudProviders),
            conversationStore: stores.conversations,
            memoryStore: stores.memories,
            projectStore: stores.projects,
            promptStore: stores.prompts,
            personaStore: stores.personas,
            taskStore: stores.tasks,
            projects: ProjectInteractor(projectStore: stores.projects, conversationStore: stores.conversations),
            profileStore: stores.profile,
            eraser: makeEraser(stores: stores, notifications: notifications, syncScheduler: synchronisation.scheduler, siteIcons: siteIcons),
            chatImport: ChatImportInteractor(store: stores.conversations, pictureLabel: Strings.importPicture, now: now),
            syncStore: stores.sync,
            sync: synchronisation.interactor,
            syncScheduler: synchronisation.scheduler,
            syncHooks: syncHooks,
            cloudUsageStore: stores.cloudUsage,
            meaningSearch: stores.meaningSearch,
            watchLink: .live(),
            recordingTranscription: .live(),
            tourStore: .live(),
            tourLaunch: tourLaunch,
            now: now,
            clipboard: .system
        )
    }

    /// Erases the stores and everything kept beside them: the notifications shown, the schedule of syncs, this
    /// device's copy of the tasks, the icons of sources' sites, and the key for asking about the cloud plan. The cloud
    /// providers' keys and the index for searching by meaning go with the stores.
    private static func makeEraser(
        stores: Stores,
        notifications: NotificationProvider,
        syncScheduler: SyncScheduler,
        siteIcons: SiteIconProvider
    ) -> EraseInteractor {
        let erased = EraseInteractor.Stores(
            conversations: stores.conversations,
            projects: stores.projects,
            memories: stores.memories,
            prompts: stores.prompts,
            personas: stores.personas,
            profile: stores.profile,
            settings: stores.settings,
            cloudProviders: stores.cloudProviders,
            meaningSearch: stores.meaningSearch
        )
        return EraseInteractor(stores: erased, removeNotifications: notifications.removeAll) {
            await syncScheduler.stopAndReset()
            await forgetTasks(stores.tasks)
            await siteIcons.clear()
            forgetCloudKey(stores.cloudUsage)
        }
    }

    /// Forgets the key for asking about the cloud plan, as erasing does. A failure is logged, never the key.
    private static func forgetCloudKey(_ store: CloudUsageStore) {
        do {
            try store.removeKey()
        } catch {
            Logger(for: AppDependencies.self).error("Forgetting the cloud usage key failed")
        }
    }

    /// The icons of sources' sites, asked for only while the pages of a search may be read: fetching one tells the
    /// site that this device read about it.
    private static func makeSiteIcons(settingsStore: SettingsStore) -> SiteIconProvider {
        SiteIconProvider.live().onlyWhen { await settingsStore.settings.isPageReadingEnabled }
    }

    /// Sync against the hub, and what decides when it runs. Each store tells sync of the changes made on this
    /// device: a deletion is noted at once, and a sync follows a few seconds after any change.
    private static func makeSync(
        stores: Stores,
        provider: SyncDataProvider,
        hooks: SyncHooks
    ) -> (interactor: SyncInteractor, scheduler: SyncScheduler) {
        let synced = SyncInteractor.Stores(
            conversations: stores.conversations,
            projects: stores.projects,
            memories: stores.memories,
            tasks: stores.tasks,
            sync: stores.sync
        )
        let sync = SyncInteractor(
            stores: synced,
            provider: provider,
            isBusy: { hooks.isBusy($0) },
            didApplyRemote: { hooks.didApplyRemote($0) },
            didReceiveTaskResults: { hooks.didReceiveTaskResults($0) }
        )
        let scheduler = SyncScheduler(store: stores.sync, interactor: sync)
        let syncStore = stores.sync
        let record: @MainActor (SyncLocalChangeKind) -> Void = { change in
            syncStore.record(change)
            scheduler.localChangeHappened()
        }
        stores.conversations.onLocalChange = record
        stores.projects.onLocalChange = record
        stores.memories.onLocalChange = record
        stores.tasks.onLocalChange = record
        return (sync, scheduler)
    }

    /// Lets go of this device's copy of the tasks once sync has been forgotten, as erasing does. They live on the hub,
    /// which keeps running them; a copy that cannot be removed is read again from the hub when sync is next set up.
    private static func forgetTasks(_ store: TaskStore) async {
        do {
            try await store.deleteAll()
        } catch {
            Logger(for: AppDependencies.self).error("Removing the scheduled tasks failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: Simulator stand-ins

    /// The words a scripted voice conversation hears, given when the simulator launches the app as the argument
    /// `-HearthVoiceScript "words"`. `nil` on a device, in a release build, and when the argument is left out.
    private static var voiceScript: String? {
        #if DEBUG && targetEnvironment(simulator)
        UserDefaults.standard.string(forKey: "HearthVoiceScript")
        #else
        nil
        #endif
    }

    /// The device's cameras. The simulator has none, so a debug build there is given a drawn test card.
    private static func makeCamera() -> CameraProvider {
        #if DEBUG && targetEnvironment(simulator)
        .simulated()
        #else
        .live()
        #endif
    }

    /// The recogniser, or in the simulator a listener that hears the scripted words when a script is given.
    private static func makeDictation() -> DictationProvider {
        #if DEBUG && targetEnvironment(simulator)
        if let voiceScript {
            return .scripted(words: voiceScript)
        }
        #endif
        return .live()
    }

    /// The speech server and the audio player. A scripted conversation is silent and asks nothing of the speech server.
    private static func makeSpeech() -> SpeechInteractor {
        #if DEBUG && targetEnvironment(simulator)
        if voiceScript != nil {
            return SpeechInteractor(speech: .silent, playback: .silent)
        }
        #endif
        return SpeechInteractor(speech: .live(), playback: .live())
    }
}
