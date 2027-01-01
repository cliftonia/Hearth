import Foundation
import HearthDomain
@testable import HearthUI
import Testing

/// The chats a search finds by what they mean, listed beneath those it finds by their words: after them, never in
/// their way, and never for words that are no longer the ones typed.
@MainActor
struct SidebarRelatedSearchTests {
    private typealias Pauses = SidebarSearchTests.Pauses

    private static let garden = Conversation(title: "Garden", messages: [Message(role: .user, text: "When do I plant tomatoes?")])
    private nonisolated static let trip = Conversation(title: "Trip", messages: [
        Message(role: .user, text: "Any ideas?"),
        Message(role: .assistant, text: "Where to **travel** in summer depends on the weather you like.")
    ])
    private static let boat = Conversation(title: "Boat", messages: [Message(role: .user, text: "Paint the hull.")])

    /// The chat list over the three saved chats, with a search that does not wait.
    private func makeTestSubject() async throws -> SidebarPresenter {
        let store = PresenterFixtures.conversationStore([Self.garden, Self.trip, Self.boat])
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

    /// The trip chat as a search by meaning gives it: found by its reply.
    private nonisolated static var tripFound: ChatSearchResult {
        let message = trip.messages[1]
        let match = ChatSearchMatch(messageID: message.id, role: message.role, snippet: ChatSearchSnippet(of: message.text, terms: []))
        return ChatSearchResult(conversationID: trip.id, match: match)
    }

    /// What a search by meaning gives for the words: the trip for tomatoes, and nothing for anything else.
    private nonisolated static func related(to query: String) -> [ChatSearchResult] {
        query == "tomatoes" ? [tripFound] : []
    }

    /// Lets other tasks run until the words have been searched for, or for long enough that they never will be.
    private func waitForWordResults(of subject: SidebarPresenter) async {
        for _ in 0..<10_000 where subject.viewModel.searchResults == nil {
            await Task.yield()
        }
    }

    @Test func `the related chats are listed apart with the message's line, and are asked for without the chats the words found`() async throws {
        let subject = try await makeTestSubject()
        let excluded = DeletedIDs<Set<Conversation.ID>>()
        subject.search.related = { _, _, _, found in
            excluded.record(found)
            return [Self.tripFound]
        }
        let recorder = SidebarSearchTests.Recorder()
        subject.delegate = recorder

        subject.viewModel.query = "tomatoes"
        await subject.searchTask?.value

        #expect(subject.viewModel.searchResults?.map(\.row.title) == ["Garden"])
        let related = try #require(subject.viewModel.relatedResults.first)
        #expect(subject.viewModel.relatedResults.count == 1)
        #expect(related.row.title == "Trip")
        #expect(related.match?.speaker == "Hearth")
        #expect(related.match?.snippet == "Where to travel in summer depends on the weather you like.")
        #expect(related.match?.emphasis.isEmpty == true)
        #expect(excluded.all == [[Self.garden.id]])

        subject.selectAction(related.id, at: related.match?.messageID)
        #expect(recorder.opened == [Self.trip.id])
        #expect(recorder.messages == [Self.trip.messages[1].id])
    }

    @Test func `the chats the words found are shown at once, as they always were, and the related ones when they come`() async throws {
        let subject = try await makeTestSubject()
        let pauses = Pauses()
        subject.search.related = { _, _, _, _ in
            try? await pauses.wait(.zero)
            return [Self.tripFound]
        }

        subject.viewModel.query = "tomatoes"
        await waitForWordResults(of: subject)

        #expect(subject.viewModel.searchResults?.map(\.row.title) == ["Garden"])
        #expect(subject.viewModel.searchResults?.first?.match?.snippet == "…do I plant tomatoes?")
        #expect(subject.viewModel.relatedResults.isEmpty)

        while await pauses.asked.isEmpty {
            await Task.yield()
        }
        await pauses.end()
        await subject.searchTask?.value
        #expect(subject.viewModel.searchResults?.map(\.row.title) == ["Garden"])
        #expect(subject.viewModel.relatedResults.map(\.row.title) == ["Trip"])
    }

    @Test func `with the server off or the search switched off there is no related group, and what the words found is unchanged`() async throws {
        let subject = try await makeTestSubject()

        subject.viewModel.query = "tomatoes"
        await subject.searchTask?.value

        #expect(subject.viewModel.searchResults?.map(\.row.title) == ["Garden"])
        #expect(subject.viewModel.relatedResults.isEmpty)
    }

    @Test func `what was related to words since typed over is never shown`() async throws {
        let subject = try await makeTestSubject()
        let pauses = Pauses()
        subject.search.related = { query, _, _, _ in
            try? await pauses.wait(.zero)
            return Self.related(to: query)
        }
        subject.viewModel.query = "tomatoes"
        while await pauses.asked.isEmpty {
            await Task.yield()
        }
        let overtaken = subject.searchTask

        subject.viewModel.query = "hull"
        while await pauses.asked.count < 2 {
            await Task.yield()
        }
        await pauses.end()
        await overtaken?.value
        await subject.searchTask?.value

        #expect(subject.viewModel.searchResults?.map(\.row.title) == ["Boat"])
        #expect(subject.viewModel.relatedResults.isEmpty)
    }

    @Test func `the related chats go when the field is emptied, and when other words are searched for`() async throws {
        let subject = try await makeTestSubject()
        subject.search.related = { query, _, _, _ in Self.related(to: query) }
        subject.viewModel.query = "tomatoes"
        await subject.searchTask?.value
        #expect(subject.viewModel.relatedResults.count == 1)

        subject.viewModel.query = "hull"
        await subject.searchTask?.value
        #expect(subject.viewModel.relatedResults.isEmpty)

        subject.viewModel.query = "tomatoes"
        await subject.searchTask?.value
        subject.viewModel.query = ""
        #expect(subject.viewModel.relatedResults.isEmpty)
        #expect(subject.viewModel.searchResults == nil)
    }

    @Test func `it is not said that no chat was found while the related chats are awaited, and it is once none came`() async throws {
        let subject = try await makeTestSubject()
        let pauses = Pauses()
        subject.search.related = { _, _, _, _ in
            try? await pauses.wait(.zero)
            return []
        }

        subject.viewModel.query = "zeppelin"
        while await pauses.asked.isEmpty {
            await Task.yield()
        }
        #expect(subject.viewModel.searchResults?.isEmpty == true)
        #expect(subject.viewModel.isRelatedPending)
        #expect(!subject.viewModel.isSearchEmpty)

        await pauses.end()
        await subject.searchTask?.value
        #expect(!subject.viewModel.isRelatedPending)
        #expect(subject.viewModel.isSearchEmpty)
    }

    @Test func `the waiting ends when the words are typed over or the field is emptied`() async throws {
        let subject = try await makeTestSubject()
        let pauses = Pauses()
        subject.search.related = { _, _, _, _ in
            try? await pauses.wait(.zero)
            return []
        }
        subject.viewModel.query = "zeppelin"
        while await pauses.asked.isEmpty {
            await Task.yield()
        }
        let overtaken = subject.searchTask

        subject.viewModel.query = ""
        #expect(!subject.viewModel.isRelatedPending)
        await pauses.end()
        await overtaken?.value

        #expect(!subject.viewModel.isRelatedPending)
        #expect(!subject.viewModel.isSearchEmpty)
    }
}
