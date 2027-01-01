import Foundation
import HearthDomain
@testable import HearthUI
import Testing

/// The tags in the chat list: which are listed and with what counts, narrowing the list to one tag's chats, the tag
/// letting go once no chat carries it, and searching by a tag and within one.
@MainActor
struct SidebarTagsTests {
    private static let garden = Conversation(title: "Garden", messages: [Message(role: .user, text: "Plant the tomatoes?")], tags: ["Plants", "to do"])
    private static let herbs = Conversation(title: "Herbs", messages: [Message(role: .user, text: "Basil likes sun.")], tags: ["plants", "kitchen", "later"])
    private static let boat = Conversation(title: "Boat", messages: [Message(role: .user, text: "Paint the hull before the tomatoes ripen.")])
    private static let secret = Conversation(title: "Surprise", messages: [Message(role: .user, text: "Tomatoes for her birthday.")], isPrivate: true)

    /// The chat list over the four saved chats, with a search that does not wait.
    private func makeTestSubject() async throws -> (subject: SidebarPresenter, store: ConversationStore) {
        let store = PresenterFixtures.conversationStore([Self.garden, Self.herbs, Self.boat, Self.secret])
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
        return (subject, store)
    }

    /// Types the words and waits for the search they start.
    private func search(_ query: String, with subject: SidebarPresenter) async {
        subject.viewModel.query = query
        await subject.searchTask?.value
    }

    private func titles(of subject: SidebarPresenter) -> [String] {
        subject.groups.flatMap(\.rows).map(\.title).sorted()
    }

    @Test func `the tags in use are listed in alphabetical order with their chats counted, and none while a search matches none`() async throws {
        let (subject, _) = try await makeTestSubject()

        #expect(subject.tags == [
            TagCount(name: "kitchen", count: 1), TagCount(name: "later", count: 1), TagCount(name: "Plants", count: 2), TagCount(name: "to do", count: 1)
        ])

        subject.viewModel.query = "LA"
        #expect(subject.tags.map(\.name) == ["later", "Plants"])
        subject.viewModel.query = "zebra"
        #expect(subject.tags.isEmpty)
    }

    @Test func `choosing a tag lists its chats alone, and choosing it again or letting it go lists every chat`() async throws {
        let (subject, _) = try await makeTestSubject()

        subject.selectTagAction("Plants")
        #expect(subject.selectedTag == "Plants")
        #expect(titles(of: subject) == ["Garden", "Herbs"])

        subject.selectTagAction("plants")
        #expect(subject.selectedTag == nil)
        #expect(titles(of: subject) == ["Boat", "Garden", "Herbs", "Surprise"])

        subject.selectTagAction("kitchen")
        #expect(titles(of: subject) == ["Herbs"])
        subject.clearTagAction()
        #expect(titles(of: subject).count == 4)
    }

    @Test func `once the last chat with the tag loses it the list shows every chat again, and the tag stays let go`() async throws {
        let (subject, store) = try await makeTestSubject()
        subject.selectTagAction("kitchen")

        try await store.removeTag("kitchen", from: Self.herbs.id)

        #expect(subject.selectedTag == nil)
        #expect(titles(of: subject).count == 4)

        // The view tells the list that the tag has gone; given to a chat again later, it no longer narrows the list.
        subject.tagsChangedAction()
        try await store.addTags("kitchen", to: Self.boat.id)

        #expect(subject.selectedTag == nil)
        #expect(titles(of: subject).count == 4)
    }

    @Test func `looking at a project lets the tag go, and lists no tags`() async throws {
        let (subject, _) = try await makeTestSubject()
        subject.selectTagAction("Plants")

        subject.selectProjectAction(Project.ID(UUID()))
        #expect(subject.viewModel.selectedTag == nil)

        subject.selectTagAction("Plants")
        subject.reset()
        #expect(subject.selectedTag == nil)
    }

    @Test func `a chat found by a tag says which, and opens where it rests`() async throws {
        let (subject, _) = try await makeTestSubject()

        await search("kit", with: subject)

        let found = try #require(subject.viewModel.searchResults)
        #expect(found.map(\.row.title) == ["Herbs"])
        #expect(found.first?.match == SidebarSearchMatchViewConfiguration(messageID: nil, speaker: "Tag", snippet: "kitchen", emphasis: []))
    }

    @Test func `while a tag's chats are listed, only they are searched`() async throws {
        let (subject, _) = try await makeTestSubject()

        await search("tomatoes", with: subject)
        #expect(subject.viewModel.searchResults?.map(\.row.title).sorted() == ["Boat", "Garden", "Surprise"])

        subject.selectTagAction("Plants")
        subject.searchAction()
        await subject.searchTask?.value

        #expect(subject.viewModel.searchResults?.map(\.row.title) == ["Garden"])
        #expect(subject.searchKey.tag == "Plants")
    }

    @Test func `a chat found by a tag and in a message shows the message, which a tap jumps to`() async throws {
        let (subject, store) = try await makeTestSubject()
        try await store.addTags("tomatoes", to: Self.boat.id)

        await search("tomatoes", with: subject)

        let found = try #require(subject.viewModel.searchResults?.first { $0.row.title == "Boat" })
        #expect(found.match?.messageID == Self.boat.messages[0].id)
        #expect(found.match?.speaker != "Tag")
    }

    @Test func `the search is given every chat and told the tag, so choosing a tag does not have the chats read again`() async throws {
        let (subject, store) = try await makeTestSubject()
        let asked = DeletedIDs<Int>()
        let scopes = DeletedIDs<ChatSearchScope>()
        let live = subject.search
        subject.search.results = { query, conversations, scope in
            asked.record(conversations.count)
            scopes.record(scope)
            return await live.results(query, conversations, scope)
        }

        await search("tomatoes", with: subject)
        subject.selectTagAction("Plants")
        subject.searchAction()
        await subject.searchTask?.value

        #expect(asked.all == [store.conversations.count, store.conversations.count])
        #expect(scopes.all == [ChatSearchScope(), ChatSearchScope(tag: "plants")])
        #expect(subject.viewModel.searchResults?.map(\.row.title) == ["Garden"])
    }

    @Test func `a row is read out with the first two of its chat's tags`() async throws {
        let (subject, _) = try await makeTestSubject()

        let rows = subject.groups.flatMap(\.rows)

        #expect(rows.first { $0.title == "Herbs" }?.tags == ["plants", "kitchen"])
        #expect(rows.first { $0.title == "Boat" }?.tags.isEmpty == true)
    }
}
