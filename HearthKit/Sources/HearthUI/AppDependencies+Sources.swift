import Foundation
import HearthDomain

/// Where the app's data comes from: the servers and files on the device, or, when the simulator or a Mac launches a
/// debug build with `-HearthScreenshots YES`, stand-ins holding the README's sample data.
struct AppSources {
    /// The settings of a first launch.
    let settings: ServerSettings
    /// The hub the Sync page starts with.
    let hubAddress: String
    let chat: ChatDataProvider
    let conversations: ConversationDataProvider
    let projects: ProjectDataProvider
    /// Where the texts of the projects' reference files are kept, apart from the projects.
    let projectDocuments: ProjectDocumentProvider
    let memories: MemoryDataProvider
    let prompts: PromptDataProvider
    let personas: PersonaDataProvider
    let tasks: TaskDataProvider
    let syncStore: SyncStoreProvider
    let sync: SyncDataProvider
    /// The cloud service's word on the plan, and the key for asking it.
    let cloudUsage: CloudUsageProvider
    /// The cloud providers the user reaches with keys of their own. The chat is routed through the same one, so
    /// that what a provider says of its models is known to both.
    let cloudProviders: CloudProviderDataProvider

    /// The real thing, unless a debug build in the simulator or on a Mac asked for the screenshot stand-ins.
    static func make(defaults: AppDefaults) -> AppSources {
        #if DEBUG && (targetEnvironment(simulator) || targetEnvironment(macCatalyst))
        if UserDefaults.standard.bool(forKey: "HearthScreenshots") {
            return screenshots()
        }
        #endif
        let cloudProviders = CloudProviderDataProvider.live()
        return AppSources(
            settings: ServerSettings(
                ollamaAddress: defaults.ollamaAddress,
                searchAddress: defaults.searchAddress,
                speechAddress: defaults.speechAddress,
                imageAddress: defaults.imageAddress,
                defaultModelID: defaults.modelName.isEmpty ? nil : ChatModel.ID(defaults.modelName)
            ),
            hubAddress: defaults.hubAddress,
            chat: .live(cloud: cloudProviders),
            conversations: .live(),
            projects: .live(),
            projectDocuments: .live(),
            memories: .live(),
            prompts: .live(),
            personas: .live(),
            tasks: .live(),
            syncStore: .live(),
            sync: .live(),
            cloudUsage: .live(),
            cloudProviders: cloudProviders
        )
    }
}

#if DEBUG && (targetEnvironment(simulator) || targetEnvironment(macCatalyst))
extension AppSources {
    /// Placeholder addresses that name no real machine, a server listing sample models, a hub that keeps what it is
    /// sent, a cloud plan whose key counts as saved and whose usage is a sample, and stores that start with the sample
    /// chats, project, memories and tasks of a made-up Sam.
    private static func screenshots() -> AppSources {
        let samples = ScreenshotSamples()
        let hubAddress = "https://my-server:8765"
        return AppSources(
            settings: ServerSettings(
                ollamaAddress: "https://my-server:11434",
                searchAddress: "https://my-server:8888",
                speechAddress: "https://my-server:8880",
                imageAddress: "https://my-server:8188",
                fullName: "Sam",
                nickname: "Sam",
                defaultModelID: ScreenshotSamples.model,
                customInstructions: "Keep answers short and use metric units.",
                isReplyNotificationsEnabled: true,
                isTaskNotificationsEnabled: true
            ),
            hubAddress: hubAddress,
            chat: .screenshots(models: ScreenshotSamples.models),
            conversations: .seeded(.live(), with: samples.conversations),
            projects: .seeded(.live(), with: samples.projects),
            projectDocuments: .live(),
            memories: .seeded(.live(), with: samples.memories),
            prompts: .live(),
            personas: .live(),
            tasks: .seeded(.live(), with: samples.tasks),
            syncStore: .screenshots(settings: SyncSettings(hubAddress: hubAddress, isEnabled: true)),
            sync: .screenshots,
            cloudUsage: .screenshots,
            cloudProviders: .inMemory()
        )
    }
}
#endif
