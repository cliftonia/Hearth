import Foundation
import HearthDomain
@testable import HearthUI
import Testing

/// How the settings keep every change as it is made, the switches with side effects, and the erasing of everything.
@MainActor
struct SettingsPresenterTests {
    /// The settings presenter with what it shares, and a record of what it told the coordinator and VoiceOver.
    @MainActor
    final class Fixture {
        let settingsStore: SettingsStore
        let conversationStore = PresenterFixtures.conversationStore([Conversation(title: "Holiday")])
        let profileStore = PresenterFixtures.profileStore()
        /// What is remembered; a test that needs writes to fail puts a store of its own here before making the subject.
        var memoryStore = PresenterFixtures.memoryStore()
        /// The chat server the settings ask to tidy the memories; it answers nothing until a test says otherwise.
        var chat = PresenterFixtures.chat
        let promptStore = PresenterFixtures.promptStore()
        let personaStore = PresenterFixtures.personaStore()
        let syncStore = PresenterFixtures.syncStore()
        /// The key for asking about the cloud plan as the device keeps it, and how the cloud service answers with it.
        let cloud = CloudUsageFixture()
        private(set) lazy var cloudUsageStore = CloudUsageStore(provider: cloud.provider)
        /// The embedding models the chat server lists, and what its index of meanings is kept in: the last file
        /// written, or none.
        var embeddingModels: [String] = []
        let meaningFile = DeletedIDs<Data?>()
        private(set) lazy var meaningSearch: MeaningSearchStore = {
            let store = MeaningSearchStore(
                provider: MeaningSearchDataProvider(
                    embed: { _, _, texts in texts.map { _ in [1, 0] } },
                    fetchModels: { [embeddingModels] _ in embeddingModels },
                    save: { [meaningFile] in meaningFile.record($0) },
                    delete: { [meaningFile] in meaningFile.record(nil) }
                ),
                settingsStore: settingsStore,
                conversationStore: conversationStore
            )
            // Told as the app tells it, once the settings and the saved chats have been read.
            store.settingsLoaded()
            store.chatsLoaded()
            return store
        }()
        let modelStore: ModelStore
        let notifications: NotificationsFixture
        private(set) var syncNowCount = 0
        /// How often the scheduler was told that the sync settings changed.
        private(set) var settingsChangedCount = 0
        /// What a hub check answers.
        var checkAnswer: SyncHubCheckKind = .reachable
        /// How many models the chat server offers; `nil` when it cannot be reached.
        var modelCount: Int? = 0
        /// The biometrics the device has, and whether its owner passes when asked.
        var biometry: BiometryKind = .faceID
        var isOwner = true
        private(set) var authenticationReasons: [String] = []
        private(set) var announcements: [String] = []
        private(set) var didQuietChat = false
        private(set) var eraseCount = 0
        /// What bringing in the chats of a file does; nothing is brought in until a test says otherwise.
        var importChats: @MainActor (URL) async throws -> ChatImportInteractor.Outcome = { _ in ChatImportInteractor.Outcome(importedCount: 0) }
        private(set) var finishCount = 0
        private(set) var chatServerChangeCount = 0
        private(set) var tourRequestCount = 0
        var now = Date(timeIntervalSince1970: 1_794_788_100)

        /// - Parameter cloud: The cloud providers the settings show; left out, there are none set up and none answer.
        init(
            settings: ServerSettings = ServerSettings(ollamaAddress: "https://a.example"),
            permission: NotificationPermissionKind = .notDetermined,
            cloud: CloudProviderStore? = nil
        ) {
            settingsStore = SettingsStore(defaults: ServerSettings(), load: { try? JSONEncoder().encode(settings) }, save: { _ in })
            notifications = NotificationsFixture(permission: permission)
            let names = ["llama3.2:latest"]
            modelStore = ModelStore(fetchModels: { _ in names.map { ChatModel(id: ChatModel.ID($0)) } }, cloud: cloud)
        }

        func makeTestSubject() -> SettingsPresenter {
            let stores = EraseInteractor.Stores(
                conversations: conversationStore,
                projects: PresenterFixtures.projectStore(),
                memories: memoryStore,
                prompts: promptStore,
                personas: personaStore,
                profile: profileStore,
                settings: settingsStore,
                cloudProviders: modelStore.cloud
            )
            let subject = SettingsPresenter(dependencies: SettingsPresenter.Dependencies(
                settingsStore: settingsStore,
                memoryStore: memoryStore,
                promptStore: promptStore,
                personaStore: personaStore,
                profileStore: profileStore,
                modelStore: modelStore,
                cloudUsageStore: cloudUsageStore,
                meaningSearch: meaningSearch,
                tidyPlan: { [chat] in try await chat.tidyPlan(for: $0, model: $1, settings: $2) },
                speech: PresenterFixtures.speech,
                image: PresenterFixtures.image,
                eraser: EraseInteractor(stores: stores),
                importChats: { try await self.importChats($0) },
                authentication: AuthenticationProvider(authenticate: { await self.answer($0) }, biometry: { [biometry] in biometry }),
                notifications: notifications.provider,
                fetchModels: { _ in try await self.countModels() },
                quietChat: { self.didQuietChat = true },
                sync: SettingsPresenter.SyncControls(
                    store: syncStore,
                    syncNow: { self.syncNowCount += 1 },
                    check: { _, _ in self.checkAnswer },
                    settingsChanged: { self.settingsChangedCount += 1 }
                ),
                announce: { self.announcements.append($0) },
                now: { self.now }
            ))
            subject.delegate = self
            return subject
        }

        private func answer(_ reason: String) -> Bool {
            authenticationReasons.append(reason)
            return isOwner
        }

        private func countModels() throws -> Int {
            guard let modelCount else {
                throw PresenterFixtures.Unreachable()
            }
            return modelCount
        }
    }

    @Test func `names typed on the profile page are kept, trimmed, when the field is left`() async {
        let fixture = Fixture()
        let subject = fixture.makeTestSubject()
        await subject.loadAction()

        subject.viewModel.fullName = "  Sam Example "
        subject.viewModel.nickname = "Sam"
        subject.viewModel.customInstructions = "Be brief.\n"
        #expect(fixture.settingsStore.settings.nickname.isEmpty)
        subject.keepAction()

        #expect(fixture.settingsStore.settings.profile == UserProfile(fullName: "Sam Example", nickname: "Sam"))
        #expect(fixture.settingsStore.settings.customInstructions == "Be brief.")
        #expect(fixture.finishCount == 0)
    }

    @Test func `Close keeps what was still being typed and asks for the sheet to close`() async {
        let fixture = Fixture()
        let subject = fixture.makeTestSubject()
        await subject.loadAction()

        subject.viewModel.nickname = "Sam"
        await subject.closeAction()

        #expect(fixture.settingsStore.settings.nickname == "Sam")
        #expect(fixture.finishCount == 1)
    }

    @Test func `a sheet swiped away keeps what was being typed and opens next time on the main list`() async {
        let fixture = Fixture()
        let subject = fixture.makeTestSubject()
        await subject.loadAction()
        subject.viewModel.path = [.profile]

        subject.viewModel.customInstructions = "Answer in French."
        await subject.sheetDidDismissAction()

        #expect(fixture.settingsStore.settings.customInstructions == "Answer in French.")
        #expect(subject.viewModel.path.isEmpty)
    }

    @Test func `switches and choices are kept at once`() async {
        let fixture = Fixture()
        let subject = fixture.makeTestSubject()
        await subject.loadAction()

        subject.viewModel.isHapticsEnabled = false
        subject.viewModel.isFollowUpsEnabled = false
        subject.viewModel.isPageReadingEnabled = false
        subject.viewModel.appearance = .dark
        subject.viewModel.imageModel = .krea2Turbo
        subject.keepAction()

        let saved = fixture.settingsStore.settings
        #expect(!saved.isHapticsEnabled)
        #expect(!saved.isFollowUpsEnabled)
        #expect(!saved.isPageReadingEnabled)
        #expect(saved.appearance == .dark)
        #expect(saved.imageModel == .krea2Turbo)
        #expect(fixture.finishCount == 0)
    }

    @Test func `keeping does not turn on the lock or a notification switch behind their own actions`() async {
        let fixture = Fixture()
        let subject = fixture.makeTestSubject()
        await subject.loadAction()

        subject.viewModel.isLockEnabled = true
        subject.viewModel.isReplyNotificationsEnabled = true
        subject.keepAction()

        #expect(!fixture.settingsStore.settings.isLockEnabled)
        #expect(!fixture.settingsStore.settings.isReplyNotificationsEnabled)
    }

    @Test func `turning Replies on asks for permission the first time and takes effect at once`() async {
        let fixture = Fixture()
        let subject = fixture.makeTestSubject()
        await subject.loadAction()

        subject.viewModel.isReplyNotificationsEnabled = true
        await subject.replyNotificationsAction()

        #expect(fixture.notifications.requestCount == 1)
        #expect(fixture.settingsStore.settings.isReplyNotificationsEnabled)
        #expect(subject.viewModel.notificationPermission == .allowed)
    }

    @Test func `a refusal leaves the switch on and is shown, and the user is not asked again`() async {
        let fixture = Fixture()
        fixture.notifications.allowsWhenAsked = false
        let subject = fixture.makeTestSubject()
        await subject.loadAction()

        subject.viewModel.isReplyNotificationsEnabled = true
        await subject.replyNotificationsAction()
        subject.viewModel.isReplyNotificationsEnabled = false
        await subject.replyNotificationsAction()
        subject.viewModel.isReplyNotificationsEnabled = true
        await subject.replyNotificationsAction()

        #expect(fixture.notifications.requestCount == 1)
        #expect(subject.viewModel.notificationPermission == .denied)
        #expect(fixture.settingsStore.settings.isReplyNotificationsEnabled)
    }

    @Test func `opening the settings with Replies already on asks nothing`() async {
        let fixture = Fixture(settings: ServerSettings(isReplyNotificationsEnabled: true))
        let subject = fixture.makeTestSubject()

        await subject.loadAction()
        await subject.replyNotificationsAction()

        #expect(subject.viewModel.isReplyNotificationsEnabled)
        #expect(fixture.notifications.requestCount == 0)
    }

    @Test func `the scheduled tasks switch is kept at once and asks for permission the first time`() async {
        let fixture = Fixture()
        let subject = fixture.makeTestSubject()
        await subject.loadAction()

        subject.viewModel.isTaskNotificationsEnabled = true
        await subject.taskNotificationsAction()

        #expect(fixture.settingsStore.settings.isTaskNotificationsEnabled)
        #expect(!fixture.settingsStore.settings.isReplyNotificationsEnabled)
        #expect(fixture.notifications.requestCount == 1)
    }

    @Test func `the tour's row asks the coordinator for the tour`() {
        let fixture = Fixture()
        let subject = fixture.makeTestSubject()

        subject.tourAction()

        #expect(fixture.tourRequestCount == 1)
    }

    @Test func `erasing quiets the chat, erases through the stores, and closing afterwards writes nothing back`() async throws {
        let fixture = Fixture(settings: ServerSettings(ollamaAddress: "https://mine.example", nickname: "Sam"))
        try await fixture.conversationStore.load()
        try await fixture.profileStore.setPhoto(Data([1]))
        let subject = fixture.makeTestSubject()
        await subject.loadAction()

        await subject.eraseAction()
        await subject.sheetDidDismissAction()

        #expect(fixture.didQuietChat)
        #expect(fixture.eraseCount == 1)
        #expect(fixture.conversationStore.conversations.isEmpty)
        #expect(fixture.profileStore.photoJPEG == nil)
        #expect(fixture.settingsStore.settings == ServerSettings())
        #expect(subject.viewModel.eraseError == nil)
        #expect(fixture.chatServerChangeCount == 0)
    }

    @Test func `a photo that could not be read is said, and the old one stays`() async throws {
        let fixture = Fixture()
        try await fixture.profileStore.setPhoto(Data([1]))
        let subject = fixture.makeTestSubject()

        await subject.setPhotoAction(nil)

        #expect(subject.photoJPEG == Data([1]))
        #expect(subject.viewModel.profileError != nil)

        await subject.removePhotoAction()
        #expect(subject.photoJPEG == nil)
        #expect(subject.viewModel.profileError == nil)
    }
}

extension SettingsPresenterTests.Fixture: SettingsPresenterDelegate {
    func settingsPresenterDidFinish(_ presenter: SettingsPresenter) {
        finishCount += 1
    }

    func settingsPresenterDidChangeChatServer(_ presenter: SettingsPresenter) {
        chatServerChangeCount += 1
    }

    func settingsPresenterDidErase(_ presenter: SettingsPresenter) {
        eraseCount += 1
    }

    func settingsPresenterDidRequestTour(_ presenter: SettingsPresenter) {
        tourRequestCount += 1
    }
}
