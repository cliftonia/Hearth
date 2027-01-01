import Foundation
@testable import HearthDomain
import Testing

/// What must be so before the chats and the files are read for searching by meaning, or anything is sent: the saved
/// chats and projects have been read, and the chat server's address is the one last acted on.
@MainActor
struct MeaningSearchGateTests {
    private typealias Harness = MeaningHarness

    private static let trip = Harness.chat("Trip", ["Where should we travel in summer?"])
    private static let money = Harness.chat("Money", ["When is the tax invoice due?"])
    private static let address = "https://server.example"
    private static let halfTyped = "https://server.exam"
    private static let book = Harness.file("book.txt", passages: (1...60).map { $0 == 8 ? "A summer holiday to travel on." : "Filler \($0)." })

    nonisolated private static func settings(at address: String) -> ServerSettings {
        ServerSettings(ollamaAddress: address, isMeaningSearchEnabled: true, embeddingModel: Harness.target.model)
    }

    /// A device as it is while the app starts: the settings read, and the saved chats and projects not yet.
    @MainActor
    private final class Fixture {
        let harness = Harness()
        let settings = SettingsStore(
            defaults: ServerSettings(), load: { try? JSONEncoder().encode(MeaningSearchGateTests.settings(at: MeaningSearchGateTests.address)) }, save: { _ in }
        )
        let conversations = ConversationStore(provider: ConversationDataProvider(
            loadAll: { [MeaningSearchGateTests.trip, MeaningSearchGateTests.money] }, save: { _ in }, delete: { _ in }, deleteAll: {}
        ))
        let projects = ProjectStore(provider: ProjectDataProvider(loadAll: { [] }, save: { _ in }, delete: { _ in }, deleteAll: {}))
        /// Whether a reply is being written, and what happens while the reading waits for it to end.
        var isReplyStreaming = false
        var whileWaiting: @MainActor () -> Void = {}
        private(set) lazy var subject: MeaningSearchStore = {
            let store = MeaningSearchStore(
                provider: harness.provider, settingsStore: settings, conversationStore: conversations, sleep: { [weak self] _ in await self?.waited() }
            )
            store.documents = MeaningSearchStore.Documents(of: projects)
            store.isReplyStreaming = { [weak self] in self?.isReplyStreaming ?? false }
            store.settingsLoaded()
            return store
        }()
        private(set) var library = Project(name: "Library")

        private func waited() {
            isReplyStreaming = false
            whileWaiting()
        }

        /// The saved chats are read, and the store is told.
        func loadChats() async throws {
            try await conversations.load()
            subject.chatsLoaded()
        }

        /// Keeps a project with the book in it, without the store being told of it.
        func saveLibrary() async throws {
            library = library.updating(documents: [ProjectDocument(describing: MeaningSearchGateTests.book)])
            try await projects.save(library, adding: [MeaningSearchGateTests.book])
            library = try #require(projects.project(for: library.id))
        }

        func read() async {
            subject.refresh()
            for _ in 0..<3 {
                await subject.waitForReading()
                await Task.yield()
            }
        }

        func related(_ query: String) async -> [ChatSearchResult] {
            await subject.related(to: query, in: conversations.conversations, projectID: nil, excluding: [])
        }

        /// The address as the settings keep it when the app is left while it is being typed: kept, and not acted on.
        func keep(address: String) throws {
            try settings.update(MeaningSearchGateTests.settings(at: address))
        }
    }

    // MARK: The saved chats and projects

    @Test func `nothing is read, and nothing read before is let go of, until the saved chats have been read`() async throws {
        let fixture = Fixture()
        try await fixture.loadChats()
        await fixture.read()
        #expect(fixture.harness.savedIndex?.messageCount == 2)

        // The next launch: the app comes forward, and a search is made, before the saved chats are read.
        let launched = Fixture()
        launched.harness.state.withLock { $0.file = fixture.harness.current.file }
        await launched.read()
        _ = await launched.related("holiday ideas")
        await launched.read()
        #expect(launched.harness.savedIndex?.messageCount == 2)
        #expect(launched.harness.current.saveCount == 0)
        #expect(launched.subject.progress == nil)

        try await launched.loadChats()
        await launched.read()
        #expect(launched.subject.progress == MeaningIndexProgress(read: 2, total: 2))
        // Nothing was sent: the chats were read already.
        #expect(launched.harness.askedTexts.isEmpty)
    }

    @Test func `no passage read before is let go of until the saved projects have been read`() async throws {
        let fixture = Fixture()
        try await fixture.loadChats()
        try await fixture.saveLibrary()
        fixture.subject.projectsLoaded()
        await fixture.read()
        let fingerprint = ProjectDocument(describing: Self.book).fingerprint
        #expect(fixture.harness.savedPassages?.isWhole(Self.book.id, fingerprint: fingerprint) == true)

        // The next launch: the chats are read, and a reading begins, before the projects are.
        let launched = Fixture()
        launched.harness.state.withLock { $0.passagesFile = fixture.harness.current.passagesFile }
        try await launched.loadChats()
        await launched.read()

        #expect(launched.harness.savedPassages?.isWhole(Self.book.id, fingerprint: fingerprint) == true)
        #expect(launched.harness.current.passagesSaveCount == 0)
    }

    // MARK: The address acted on

    @Test func `an address kept half typed is sent nothing, and what was read stays for the address acted on`() async throws {
        let fixture = Fixture()
        try await fixture.loadChats()
        await fixture.read()
        #expect(fixture.harness.current.asked.count == 2)

        try fixture.keep(address: Self.halfTyped)
        await fixture.read()
        #expect(await fixture.related("holiday ideas").isEmpty)
        #expect(fixture.harness.current.asked.count == 2)

        // Typed back to what it was: what was read is still there, and only what is searched for is sent.
        try fixture.keep(address: Self.address)
        #expect(await fixture.related("holiday ideas").map(\.conversationID) == [Self.trip.id])
        #expect(fixture.harness.current.asked.count == 3)
    }

    @Test func `an address is acted on once the settings change or the index is cleared for it`() async throws {
        let fixture = Fixture()
        try await fixture.loadChats()
        await fixture.read()

        try fixture.keep(address: Self.halfTyped)
        await fixture.subject.clear()
        await fixture.read()
        #expect(fixture.harness.current.servers.suffix(2).map(\.absoluteString) == [Self.halfTyped, Self.halfTyped])

        try fixture.keep(address: Self.address)
        await fixture.read()
        #expect(fixture.harness.current.asked.count == 4)
        await fixture.subject.settingsChanged()
        await fixture.read()
        #expect(fixture.harness.current.asked.count == 6)
        #expect(fixture.harness.current.servers.last?.absoluteString == Self.address)
    }

    @Test func `an address typed while the reading waits out a reply is not read at when the wait is over`() async throws {
        let fixture = Fixture()
        try await fixture.loadChats()
        fixture.isReplyStreaming = true
        fixture.whileWaiting = { try? fixture.keep(address: Self.halfTyped) }

        await fixture.read()

        #expect(fixture.harness.current.asked.isEmpty)
    }

    @Test func `a question is not sent to an address kept half typed, and the passages are found again at the one acted on`() async throws {
        let fixture = Fixture()
        try await fixture.loadChats()
        try await fixture.saveLibrary()
        fixture.subject.projectsLoaded()
        await fixture.read()
        let askedCount = fixture.harness.current.asked.count

        try fixture.keep(address: Self.halfTyped)
        #expect(await fixture.subject.passages(of: fixture.library, for: "holiday travel") == nil)
        #expect(fixture.harness.current.asked.count == askedCount)

        try fixture.keep(address: Self.address)
        #expect(await fixture.subject.passages(of: fixture.library, for: "holiday travel")?.first?.ordinal == 8)
        #expect(fixture.harness.current.asked.count == askedCount + 1)
    }
}
