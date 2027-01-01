import Foundation
@testable import HearthDomain
import Testing

/// Searching by meaning as the app keeps it: read only while it is switched on and no reply is being written, and
/// deleted when it is switched off or everything is erased.
@MainActor
struct MeaningSearchStoreTests {
    private typealias Harness = MeaningHarness

    private static let trip = Harness.chat("Trip", ["Where should we travel in summer?"])
    private static let money = Harness.chat("Money", ["When is the tax invoice due?"])
    private static let on = ServerSettings(ollamaAddress: "https://server.example", isMeaningSearchEnabled: true, embeddingModel: Harness.target.model)

    /// The saved settings and chats of a device, and the store over them.
    @MainActor
    private final class Fixture {
        let harness = Harness()
        let settings: SettingsStore
        let conversations = ConversationStore(provider: ConversationDataProvider(
            loadAll: { [MeaningSearchStoreTests.trip, MeaningSearchStoreTests.money] }, save: { _ in }, delete: { _ in }, deleteAll: {}
        ))
        /// Whether a reply is being written; the first wait for it to end ends it.
        var isReplyStreaming = false
        /// Whether the device is saving its battery.
        let isLowPower = Box(false)
        private(set) var waitCount = 0
        private(set) lazy var subject: MeaningSearchStore = {
            let store = MeaningSearchStore(
                provider: harness.provider,
                settingsStore: settings,
                conversationStore: conversations,
                sleep: { [weak self] _ in await self?.replyEnded() },
                isLowPowerModeEnabled: { [isLowPower] in isLowPower.value }
            )
            store.isReplyStreaming = { [weak self] in self?.isReplyStreaming ?? false }
            store.settingsLoaded()
            store.chatsLoaded()
            return store
        }()

        init(settings: ServerSettings) async throws {
            self.settings = SettingsStore(defaults: ServerSettings(), load: { try? JSONEncoder().encode(settings) }, save: { _ in })
            try await conversations.load()
        }

        private func replyEnded() {
            waitCount += 1
            isReplyStreaming = false
        }

        func related(_ query: String) async -> [ChatSearchResult] {
            await subject.related(to: query, in: conversations.conversations, projectID: nil, excluding: [])
        }

        /// Begins a reading whose first request waits at the harness's gate, and returns once it does.
        func beginHeldReading() async {
            harness.state.withLock { $0.heldModel = Harness.target.model }
            subject.refresh()
            await harness.gate.arrival()
        }

        /// Lets the held request go, and waits for the reading and for one that followed it, if one did.
        func endHeldReading() async {
            await harness.gate.open()
            await subject.waitForReading()
            await subject.waitForReading()
        }

        /// Everything that holds something of the user's, with the store among it.
        var eraseStores: EraseInteractor.Stores {
            EraseInteractor.Stores(
                conversations: conversations,
                projects: ProjectStore(provider: ProjectDataProvider(loadAll: { [] }, save: { _ in }, delete: { _ in }, deleteAll: {})),
                memories: MemoryStore(provider: MemoryDataProvider(load: { [] }, save: { _ in })),
                prompts: PromptStore(provider: PromptDataProvider(load: { [] }, save: { _ in })),
                personas: PersonaStore(provider: PersonaDataProvider(load: { [] }, save: { _ in })),
                profile: ProfileStore(provider: ProfilePhotoProvider(load: { nil }, save: { _ in }, delete: {})),
                settings: settings,
                meaningSearch: subject
            )
        }
    }

    @Test func `switched off, nothing is read and nothing is found`() async throws {
        let fixture = try await Fixture(settings: ServerSettings(ollamaAddress: "https://server.example", embeddingModel: Harness.target.model))

        fixture.subject.refresh()
        await fixture.subject.waitForReading()

        #expect(await fixture.related("holiday ideas").isEmpty)
        #expect(fixture.harness.askedTexts.isEmpty)
        #expect(fixture.subject.progress == nil)
    }

    @Test func `switched on, the chats are read, how far is shown, and what is related is found`() async throws {
        let fixture = try await Fixture(settings: Self.on)

        fixture.subject.refresh()
        await fixture.subject.waitForReading()

        #expect(fixture.subject.progress == MeaningIndexProgress(read: 2, total: 2))
        #expect(await fixture.related("holiday ideas").map(\.conversationID) == [Self.trip.id])
    }

    @Test func `a cloud model chosen for it is never read with`() async throws {
        let fixture = try await Fixture(settings: Self.on)
        try fixture.settings.update(ServerSettings(ollamaAddress: "https://server.example", isMeaningSearchEnabled: true, embeddingModel: "made-up-embedder:cloud"))

        fixture.subject.refresh()
        await fixture.subject.waitForReading()

        #expect(await fixture.related("holiday ideas").isEmpty)
        #expect(fixture.harness.askedTexts.isEmpty)
    }

    @Test func `nothing is asked of the server while a reply is being written, and the reading goes on once it is`() async throws {
        let fixture = try await Fixture(settings: Self.on)
        fixture.isReplyStreaming = true

        fixture.subject.refresh()
        await fixture.subject.waitForReading()

        #expect(fixture.waitCount == 1)
        #expect(fixture.subject.progress == MeaningIndexProgress(read: 2, total: 2))
    }

    @Test func `a server that is off leaves the index as it was, without a word, and the next reading goes on`() async throws {
        let fixture = try await Fixture(settings: Self.on)
        fixture.harness.state.withLock { $0.isOff = true }

        fixture.subject.refresh()
        await fixture.subject.waitForReading()
        #expect(fixture.subject.progress == MeaningIndexProgress(read: 0, total: 2))
        #expect(await fixture.related("holiday ideas").isEmpty)

        fixture.harness.state.withLock { $0.isOff = false }
        await fixture.subject.waitForReading()
        fixture.subject.refresh()
        await fixture.subject.waitForReading()
        #expect(fixture.subject.progress == MeaningIndexProgress(read: 2, total: 2))
    }

    @Test func `switching it off deletes the index`() async throws {
        let fixture = try await Fixture(settings: Self.on)
        fixture.subject.refresh()
        await fixture.subject.waitForReading()
        #expect(fixture.harness.savedIndex?.messageCount == 2)

        try fixture.settings.update(ServerSettings(ollamaAddress: "https://server.example", embeddingModel: Harness.target.model))
        await fixture.subject.settingsChanged()

        #expect(fixture.harness.current.file == nil)
        #expect(fixture.subject.progress == nil)
    }

    @Test func `clearing deletes the index, and it is made again while searching by meaning is on`() async throws {
        let fixture = try await Fixture(settings: Self.on)
        fixture.subject.refresh()
        await fixture.subject.waitForReading()

        await fixture.subject.clear()
        #expect(fixture.harness.current.deleteCount == 1)
        await fixture.subject.waitForReading()

        #expect(fixture.harness.askedTexts.count == 4)
        #expect(fixture.harness.savedIndex?.messageCount == 2)
    }

    @Test func `erasing everything deletes the index and the setting`() async throws {
        let fixture = try await Fixture(settings: Self.on)
        fixture.subject.refresh()
        await fixture.subject.waitForReading()

        try await EraseInteractor(stores: fixture.eraseStores).eraseAll()

        #expect(fixture.harness.current.file == nil)
        #expect(!fixture.settings.settings.isMeaningSearchEnabled)
        #expect(fixture.settings.settings.embeddingModel.isEmpty)
        fixture.subject.refresh()
        await fixture.subject.waitForReading()
        #expect(fixture.harness.askedTexts.count == 2)
    }

    @Test func `erasing while the chats are read, with another reading owed, sends nothing more and leaves no index`() async throws {
        let fixture = try await Fixture(settings: Self.on)
        await fixture.beginHeldReading()
        fixture.subject.refresh()

        try await fixture.subject.erase()
        await fixture.endHeldReading()
        fixture.subject.refresh()
        await fixture.subject.waitForReading()

        #expect(fixture.harness.current.asked.count == 1)
        #expect(fixture.harness.current.file == nil)
        #expect(fixture.subject.progress == nil)
    }

    @Test func `erasing everything while the chats are read leaves no index, though the setting was still on as the chats went`() async throws {
        let fixture = try await Fixture(settings: Self.on)
        await fixture.beginHeldReading()
        fixture.subject.refresh()

        try await EraseInteractor(stores: fixture.eraseStores).eraseAll()
        await fixture.endHeldReading()

        #expect(fixture.harness.current.asked.count == 1)
        #expect(fixture.harness.current.file == nil)
    }

    @Test func `another model chosen while the chats are read stops that reading, and the new model reads every chat`() async throws {
        let fixture = try await Fixture(settings: Self.on)
        await fixture.beginHeldReading()

        try fixture.settings.update(ServerSettings(ollamaAddress: "https://server.example", isMeaningSearchEnabled: true, embeddingModel: "another-embedder"))
        await fixture.subject.settingsChanged()
        await fixture.endHeldReading()

        #expect(fixture.harness.current.models == [Harness.target.model, "another-embedder", "another-embedder"])
        #expect(fixture.harness.savedIndex?.model == "another-embedder")
        #expect(fixture.harness.savedIndex?.messageCount == 2)
    }

    @Test func `a chat made private while the chats are read is not sent`() async throws {
        let fixture = try await Fixture(settings: Self.on)
        await fixture.beginHeldReading()
        // Whichever chat was not the first to be sent is made private before its turn comes.
        let first = fixture.harness.askedTexts.first
        let late = try #require([Self.trip, Self.money].first { $0.messages[0].text != first })

        try await fixture.conversations.save(late.updating(isPrivate: true))
        await fixture.endHeldReading()

        #expect(!fixture.harness.askedTexts.contains(late.messages[0].text))
        #expect(fixture.harness.savedIndex?.chats[late.id] == nil)
    }

    @Test func `in Low Power Mode no reading is begun, and what was read is still searched`() async throws {
        let fixture = try await Fixture(settings: Self.on)
        fixture.isLowPower.value = true

        fixture.subject.refresh()
        await fixture.subject.waitForReading()
        #expect(fixture.harness.askedTexts.isEmpty)

        fixture.isLowPower.value = false
        fixture.subject.refresh()
        await fixture.subject.waitForReading()
        fixture.isLowPower.value = true

        #expect(await fixture.related("holiday ideas").map(\.conversationID) == [Self.trip.id])
        #expect(fixture.harness.askedTexts.count == 3)
    }

    @Test func `Low Power Mode switched on while the chats are read ends the reading without a wait`() async throws {
        let fixture = try await Fixture(settings: Self.on)
        await fixture.beginHeldReading()

        fixture.isLowPower.value = true
        await fixture.endHeldReading()

        #expect(fixture.harness.current.asked.count == 1)
        #expect(fixture.waitCount == 0)
        #expect(fixture.subject.progress == MeaningIndexProgress(read: 1, total: 2))
    }
}
