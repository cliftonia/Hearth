import Foundation

/// Erases everything the app keeps on the device, leaving it as it was on first launch.
public final class EraseInteractor: Sendable {
    /// Everything that holds something of the user's.
    public struct Stores: Sendable {
        let conversations: ConversationStore
        let projects: ProjectStore
        let memories: MemoryStore
        /// The saved prompts, which go with the rest.
        let prompts: PromptStore
        /// The personas, which go with the rest. Chats that used one go too, and their copies with them.
        let personas: PersonaStore
        let profile: ProfileStore
        let settings: SettingsStore
        /// The cloud providers, whose keys go with the rest; `nil` where there are none to forget.
        let cloudProviders: CloudProviderStore?
        /// The index that chats are searched by meaning with; `nil` where there is none to delete.
        let meaningSearch: MeaningSearchStore?

        public init(
            conversations: ConversationStore,
            projects: ProjectStore,
            memories: MemoryStore,
            prompts: PromptStore,
            personas: PersonaStore,
            profile: ProfileStore,
            settings: SettingsStore,
            cloudProviders: CloudProviderStore? = nil,
            meaningSearch: MeaningSearchStore? = nil
        ) {
            self.conversations = conversations
            self.projects = projects
            self.memories = memories
            self.prompts = prompts
            self.personas = personas
            self.profile = profile
            self.settings = settings
            self.cloudProviders = cloudProviders
            self.meaningSearch = meaningSearch
        }
    }

    private let stores: Stores
    /// Takes down any notifications the app has posted, which may quote a chat that is about to go.
    private let removeNotifications: @Sendable () async -> Void
    /// Stops any sync under way, turns sync off and forgets everything it knew, so that nothing erased here is
    /// ever deleted from the hub or from another device.
    private let stopSync: @MainActor @Sendable () async -> Void

    public init(
        stores: Stores,
        removeNotifications: @escaping @Sendable () async -> Void = {},
        stopSync: @escaping @MainActor @Sendable () async -> Void = {}
    ) {
        self.stores = stores
        self.removeNotifications = removeNotifications
        self.stopSync = stopSync
    }

    /// Erases the cloud providers' keys, the index for searching by meaning, the chats, the projects, the memories, the saved prompts, the personas, the
    /// profile photo and the saved settings, server addresses included, each through the store that keeps it. The
    /// keys go first. This device only: sync is stopped and turned
    /// off first, and no deletion is sent anywhere.
    ///
    /// The settings go last of what the user made: they are the one thing that cannot fail, so if anything before
    /// them cannot be erased the error is passed on with the settings, and whatever else is left, still in place
    /// to try again. The index for searching by meaning is then deleted once more: a reading of the chats that
    /// was under way while they went can have left one, and with the setting gone none is made again.
    @MainActor
    public func eraseAll() async throws {
        await removeNotifications()
        await stopSync()
        try stores.cloudProviders?.reset()
        try await stores.meaningSearch?.erase()
        try await stores.conversations.deleteAll()
        try await stores.projects.deleteAll()
        try await stores.memories.eraseAll()
        try await stores.prompts.eraseAll()
        try await stores.personas.eraseAll()
        try await stores.profile.removePhoto()
        stores.settings.reset()
        try await stores.meaningSearch?.erase()
    }
}
