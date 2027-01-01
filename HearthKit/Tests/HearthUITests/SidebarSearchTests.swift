import Foundation
import HearthDomain
@testable import HearthUI
import Testing

/// Searching the chats from the chat list: waiting for the typing to pause, what is listed, and opening a chat at
/// the message that was found.
@MainActor
struct SidebarSearchTests {
    /// The pauses a search waits for, which a test ends when it chooses.
    actor Pauses {
        private(set) var asked: [Duration] = []
        private var waiting: [CheckedContinuation<Void, Never>] = []

        /// Waits until `end` is called, then throws if the search was cancelled meanwhile, as a real wait does.
        func wait(_ duration: Duration) async throws {
            asked.append(duration)
            await withCheckedContinuation { waiting.append($0) }
            try Task.checkCancellation()
        }

        func end() {
            waiting.forEach { $0.resume() }
            waiting = []
        }
    }

    /// What the chat list asked to have opened.
    @MainActor
    final class Recorder: SidebarPresenterDelegate {
        private(set) var opened: [Conversation.ID] = []
        private(set) var messages: [Message.ID?] = []

        func sidebarPresenter(_ presenter: SidebarPresenter, didSelect id: Conversation.ID, at messageID: Message.ID?) {
            opened.append(id)
            messages.append(messageID)
        }

        func sidebarPresenter(_ presenter: SidebarPresenter, willDelete id: Conversation.ID) async {}
        func sidebarPresenter(_ presenter: SidebarPresenter, didDelete id: Conversation.ID) {}
        func sidebarPresenter(_ presenter: SidebarPresenter, didRename id: Conversation.ID, to title: String) {}
        func sidebarPresenter(_ presenter: SidebarPresenter, didRequestNewChatIn projectID: Project.ID?) {}
        func sidebarPresenterDidRequestSettings(_ presenter: SidebarPresenter) {}
        func sidebarPresenter(_ presenter: SidebarPresenter, didRequestEditing projectID: Project.ID) {}
        func sidebarPresenter(_ presenter: SidebarPresenter, didRequestProjectFor id: Conversation.ID) {}
        func sidebarPresenterDidRequestTasks(_ presenter: SidebarPresenter) {}
        func sidebarPresenterDidRequestNewProject(_ presenter: SidebarPresenter) {}
    }

    private static let garden = Conversation(title: "Garden", messages: [
        Message(role: .user, text: "When do I plant tomatoes?"),
        Message(role: .assistant, text: "Plant the tomatoes in spring, once the frost has passed.")
    ])
    private static let secret = Conversation(title: "Surprise", messages: [Message(role: .user, text: "Tomatoes for her birthday.")], isPrivate: true)
    private static let imported = Conversation(title: "Tomato history", messages: [Message(role: .user, text: "Old notes.")], isImported: true)
    private static let boat = Conversation(title: "Boat", messages: [Message(role: .user, text: "Paint the hull.")])

    /// The chat list over the four saved chats, with a search that does not wait.
    private func makeTestSubject(store: ConversationStore? = nil) async throws -> SidebarPresenter {
        let store = store ?? PresenterFixtures.conversationStore([Self.garden, Self.secret, Self.imported, Self.boat])
        try await store.load()
        let subject = SidebarPresenter(
            conversationStore: store,
            projectStore: PresenterFixtures.projectStore(),
            modelStore: ModelStore(fetchModels: { _ in [] }),
            settingsStore: PresenterFixtures.settingsStore(),
            selectedConversationID: { Conversation().id },
            now: { PresenterFixtures.moment }
        )
        subject.search.sleep = { _ in }
        return subject
    }

    /// Types the words and waits for the search they start.
    private func search(_ query: String, with subject: SidebarPresenter) async {
        // Typing starts the search; the same words again are searched for as the view asks when a chat changes.
        if subject.viewModel.query == query {
            subject.searchAction()
        } else {
            subject.viewModel.query = query
        }
        await subject.searchTask?.value
    }

    @Test func `what is found is listed best first, with who said the matching message and the words marked`() async throws {
        let subject = try await makeTestSubject()

        await search(" tomato ", with: subject)

        let found = try #require(subject.viewModel.searchResults)
        // A title that matches comes first and has no line; private and imported chats are searched like any other.
        #expect(found.map(\.row.title) == ["Tomato history", "Surprise", "Garden"])
        #expect(found.map(\.match?.speaker) == [nil, "You", "You"])
        #expect(found.map(\.row.isPrivate) == [false, true, false])
        #expect(found.last?.match?.messageID == Self.garden.messages[0].id)
        #expect(found.last?.match?.snippet == "…do I plant tomatoes?")
        #expect(found.last?.match?.emphasis == [12..<20])
        #expect(subject.groups.flatMap(\.rows).count == 4)
    }

    @Test func `a reply that matches is said to be the app's`() async throws {
        let subject = try await makeTestSubject()

        await search("frost", with: subject)

        #expect(subject.viewModel.searchResults?.map(\.match?.speaker) == ["Hearth"])
    }

    @Test func `nothing typed shows the list as it always is, at once, and a search that finds nothing an empty one`() async throws {
        let subject = try await makeTestSubject()
        #expect(subject.viewModel.searchResults == nil)

        await search("zebra", with: subject)
        #expect(subject.viewModel.searchResults == [])

        subject.viewModel.query = "   "
        #expect(subject.viewModel.searchResults == nil)
        #expect(subject.searchKey == SidebarSearchKey(query: "", projectID: nil, tag: nil, isOnScreen: true, stamps: []))
    }

    @Test func `clearing the field gives up what the search kept in memory`() async throws {
        let subject = try await makeTestSubject()
        let forgotten = DeletedIDs<String>()
        subject.search.forget = { forgotten.record("forgotten") }
        await search("boat", with: subject)
        #expect(forgotten.all.isEmpty)

        await search("", with: subject)

        #expect(forgotten.all == ["forgotten"])
    }

    @Test func `while the first search is awaited the list stays as it was, folded sections included`() async throws {
        let subject = try await makeTestSubject()
        var folds = SidebarFolds(storedValue: "")
        folds.toggle(.pinned)
        let pauses = Pauses()
        subject.search.sleep = { try await pauses.wait($0) }

        subject.viewModel.query = "boat"
        #expect(subject.viewModel.isSearching && !subject.viewModel.hasSearchResults)
        #expect(subject.viewModel.isFolded(.pinned, in: folds))

        while await pauses.asked.isEmpty {
            await Task.yield()
        }
        await pauses.end()
        await subject.searchTask?.value
        #expect(subject.viewModel.hasSearchResults)
        #expect(!subject.viewModel.isFolded(.pinned, in: folds))
    }

    @Test func `the search is told which project's chats are being looked at`() async throws {
        let garden = Project(name: "Garden")
        let projects = ProjectStore(provider: ProjectDataProvider(loadAll: { [garden] }, save: { _ in }, delete: { _ in }, deleteAll: {}))
        try await projects.load()
        let store = PresenterFixtures.conversationStore([Self.garden, Self.boat])
        try await store.load()
        let subject = SidebarPresenter(
            conversationStore: store,
            projectStore: projects,
            modelStore: ModelStore(fetchModels: { _ in [] }),
            settingsStore: PresenterFixtures.settingsStore(),
            selectedConversationID: { Conversation().id },
            now: { PresenterFixtures.moment }
        )
        let asked = DeletedIDs<Project.ID?>()
        subject.search.sleep = { _ in }
        subject.search.results = { _, _, scope in
            asked.record(scope.projectID)
            return []
        }

        await search("boat", with: subject)
        subject.selectProjectAction(garden.id)
        #expect(subject.searchKey.projectID == garden.id)
        await search("boat", with: subject)

        #expect(asked.all == [nil, garden.id])
    }

    @Test func `a chat that has gone since it was found is not listed`() async throws {
        let subject = try await makeTestSubject()
        subject.search.results = { _, _, _ in
            [ChatSearchResult(conversationID: Conversation.ID(UUID()), match: nil), ChatSearchResult(conversationID: Self.boat.id, match: nil)]
        }

        await search("anything", with: subject)

        #expect(subject.viewModel.searchResults?.map(\.row.title) == ["Boat"])
    }

    @Test func `nothing is searched for while the list is out of sight, and it is searched afresh once it is seen`() async throws {
        let store = PresenterFixtures.conversationStore([Self.garden, Self.boat])
        let subject = try await makeTestSubject(store: store)
        await search("boat", with: subject)
        subject.isOnScreen = { false }
        let hidden = subject.searchKey

        // A chat saved meanwhile neither changes what the search is run for nor is searched.
        try await store.rename(Self.boat.id, to: "Dinghy")
        #expect(subject.searchKey == hidden)
        await search("boat", with: subject)
        #expect(subject.viewModel.searchResults?.map(\.row.title) == ["Boat"])

        subject.isOnScreen = { true }
        #expect(subject.searchKey != hidden)
        await search("boat", with: subject)
        #expect(subject.viewModel.searchResults == [])
    }

    @Test func `the search waits for the typing to pause, and a letter typed meanwhile takes its place`() async throws {
        let subject = try await makeTestSubject()
        let pauses = Pauses()
        let queries = DeletedIDs<String>()
        let live = subject.search
        subject.search.sleep = { try await pauses.wait($0) }
        subject.search.results = { query, conversations, scope in
            queries.record(query)
            return await live.results(query, conversations, scope)
        }

        subject.viewModel.query = "boa"
        let overtaken = subject.searchTask
        subject.viewModel.query = "boat"
        while await pauses.asked.count < 2 {
            await Task.yield()
        }
        // Nothing is searched for, or shown, while the typing has not paused.
        #expect(queries.all.isEmpty && subject.viewModel.searchResults == nil)
        await pauses.end()
        await overtaken?.value
        await subject.searchTask?.value

        #expect(await pauses.asked == [.milliseconds(200), .milliseconds(200)])
        #expect(queries.all == ["boat"])
        #expect(subject.viewModel.searchResults?.map(\.row.title) == ["Boat"])
    }

    @Test func `a search overtaken while it runs shows nothing of its own`() async throws {
        let subject = try await makeTestSubject()
        let pauses = Pauses()
        // A search that takes as long as the test lets it.
        subject.search.results = { _, _, _ in
            try? await pauses.wait(.zero)
            return [ChatSearchResult(conversationID: Self.boat.id, match: nil)]
        }

        subject.viewModel.query = "boat"
        let overtaken = subject.searchTask
        while await pauses.asked.isEmpty {
            await Task.yield()
        }
        subject.viewModel.query = ""
        await pauses.end()
        await overtaken?.value

        #expect(subject.viewModel.searchResults == nil)
    }

    @Test func `the chats are searched again when one of them changes, and only while something is searched for`() async throws {
        let store = PresenterFixtures.conversationStore([Self.garden, Self.boat])
        let subject = try await makeTestSubject(store: store)
        let idle = subject.searchKey
        try await store.rename(Self.boat.id, to: "Dinghy")
        #expect(subject.searchKey == idle)

        await search("mast", with: subject)
        let before = subject.searchKey
        #expect(subject.viewModel.searchResults == [])
        let rigged = try #require(store.conversation(for: Self.boat.id))
        try await store.save(rigged.updating(messages: rigged.messages + [Message(role: .assistant, text: "Step the mast first.")]))

        #expect(subject.searchKey != before)
        await search("mast", with: subject)
        #expect(subject.viewModel.searchResults?.map(\.row.title) == ["Dinghy"])
    }

    @Test func `choosing a chat that was found asks for it to be opened at the message found`() async throws {
        let subject = try await makeTestSubject()
        let recorder = Recorder()
        subject.delegate = recorder
        await search("frost", with: subject)
        let found = try #require(subject.viewModel.searchResults?.first)

        subject.selectAction(found.row.id, at: found.match?.messageID)
        subject.selectAction(Self.boat.id)

        #expect(recorder.opened == [Self.garden.id, Self.boat.id])
        #expect(recorder.messages == [Self.garden.messages[1].id, nil])
    }

    // MARK: Opening the chat at the message

    /// The chat screen on a new chat, over a store that holds the garden chat.
    private func makeChatPresenter() async throws -> ChatPresenter {
        let store = PresenterFixtures.conversationStore([Self.garden, Self.boat])
        try await store.load()
        return PresenterFixtures.chatPresenter(conversationStore: store)
    }

    @Test func `a chat opened at a message is shown and asked to scroll to it, once`() async throws {
        let subject = try await makeChatPresenter()
        let reply = Self.garden.messages[1]

        await subject.openAction(Self.garden.id, at: reply.id)

        #expect(subject.viewModel.conversation.id == Self.garden.id)
        #expect(subject.viewModel.scrollRequestID == reply.id)
        #expect(subject.takeScrollRequest() == reply.id)
        #expect(subject.takeScrollRequest() == nil)

        // The chat that is already open is not opened again, and still goes to the message.
        await subject.openAction(Self.garden.id, at: Self.garden.messages[0].id)
        #expect(subject.viewModel.scrollRequestID == Self.garden.messages[0].id)
    }

    @Test func `a message that has gone from the chat since it was found is not scrolled to, nor one of a chat that has gone`() async throws {
        let subject = try await makeChatPresenter()

        // The message was deleted, or its version set aside, after the search found it.
        await subject.openAction(Self.garden.id, at: Message.ID(UUID()))
        #expect(subject.viewModel.conversation.id == Self.garden.id)
        #expect(subject.viewModel.scrollRequestID == nil)

        // The chat itself was deleted: the open chat stays, and is not searched for the other chat's message.
        await subject.openAction(Conversation.ID(UUID()), at: Self.garden.messages[0].id)
        #expect(subject.viewModel.conversation.id == Self.garden.id)
        #expect(subject.viewModel.scrollRequestID == nil)
    }

    @Test func `going to a message leaves the foot only where nothing tracks it, and only for a message that is not the last`() {
        let messages = Self.garden.messages

        #expect(MessageJump.leavesFoot(for: messages[0].id, in: messages, isFootTracked: false))
        #expect(!MessageJump.leavesFoot(for: messages[1].id, in: messages, isFootTracked: false))
        #expect(!MessageJump.leavesFoot(for: messages[0].id, in: messages, isFootTracked: true))
    }

    @Test func `a message still to be scrolled to is forgotten when another chat is opened`() async throws {
        let subject = try await makeChatPresenter()
        await subject.openAction(Self.garden.id, at: Self.garden.messages[1].id)

        await subject.openAction(Self.boat.id, at: nil)

        #expect(subject.viewModel.conversation.id == Self.boat.id)
        #expect(subject.viewModel.scrollRequestID == nil)
    }
}
