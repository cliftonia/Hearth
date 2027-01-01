import Foundation
import HearthDomain
@testable import HearthUI
import Testing

/// That the chat list never rests on what a search found for words other than those in the field.
@MainActor
struct SidebarSearchStaleTests {
    private static let garden = Conversation(title: "Garden", messages: [Message(role: .user, text: "A soothing habit.")])
    private static let boat = Conversation(title: "Boat", messages: [Message(role: .user, text: "Paint the hull.")])

    /// The chat list over the two saved chats.
    private func makeTestSubject(projects: [Project] = []) async throws -> SidebarPresenter {
        let store = PresenterFixtures.conversationStore([Self.garden, Self.boat])
        try await store.load()
        let projectStore = ProjectStore(provider: ProjectDataProvider(loadAll: { projects }, save: { _ in }, delete: { _ in }, deleteAll: {}))
        try await projectStore.load()
        return SidebarPresenter(
            conversationStore: store,
            projectStore: projectStore,
            modelStore: ModelStore(fetchModels: { _ in [] }),
            settingsStore: PresenterFixtures.settingsStore(),
            selectedConversationID: { Conversation().id },
            now: { PresenterFixtures.moment }
        )
    }

    /// A search that answers only when the test lets it, with a different chat for each thing searched for, and
    /// whether or not it was cancelled meanwhile, as the worst search would.
    private func slowSearch(_ answers: [String: Conversation], pauses: SidebarSearchTests.Pauses, asked: DeletedIDs<String>) -> SidebarSearch {
        SidebarSearch(
            results: { query, _, _ in
                asked.record(query)
                try? await pauses.wait(.zero)
                return answers[query].map { [ChatSearchResult(conversationID: $0.id, match: nil)] } ?? []
            },
            forget: {},
            sleep: { _ in try Task.checkCancellation() }
        )
    }

    /// Waits until the given number of searches are under way.
    private func wait(for count: Int, in asked: DeletedIDs<String>) async {
        while asked.all.count < count {
            await Task.yield()
        }
    }

    @Test func `letters typed while the first search after an empty field is still reading are the ones answered`() async throws {
        let subject = try await makeTestSubject()
        let pauses = SidebarSearchTests.Pauses()
        let asked = DeletedIDs<String>()
        subject.search = slowSearch(["Ooth": Self.garden, "Oothin": Self.boat], pauses: pauses, asked: asked)
        subject.viewModel.query = "soothing"
        subject.viewModel.query = ""

        subject.viewModel.query = "Ooth"
        await wait(for: 1, in: asked)
        let overtaken = subject.searchTask
        subject.viewModel.query = "Oothi"
        subject.viewModel.query = "Oothin"
        await wait(for: 2, in: asked)
        while await pauses.asked.count < 2 {
            await Task.yield()
        }
        await pauses.end()
        await overtaken?.value
        await subject.searchTask?.value

        #expect(asked.all == ["Ooth", "Oothin"])
        #expect(subject.viewModel.searchResults?.map(\.row.title) == ["Boat"])
    }

    @Test func `what a search found for other chats than are now looked at is not shown, and the search is made again`() async throws {
        let garden = Project(name: "Garden")
        let subject = try await makeTestSubject(projects: [garden])
        let pauses = SidebarSearchTests.Pauses()
        let asked = DeletedIDs<String>()
        subject.search = slowSearch(["Ooth": Self.garden], pauses: pauses, asked: asked)
        subject.viewModel.query = "Ooth"
        await wait(for: 1, in: asked)
        let earlier = subject.searchTask

        // Nothing overtakes the search under way, yet what it will find is no longer what is wanted.
        subject.selectProjectAction(garden.id)
        while await pauses.asked.isEmpty {
            await Task.yield()
        }
        await pauses.end()
        await earlier?.value

        #expect(subject.viewModel.searchResults == nil)
        #expect(subject.searchTask != earlier)
        await wait(for: 2, in: asked)
        while await pauses.asked.count < 2 {
            await Task.yield()
        }
        await pauses.end()
        await subject.searchTask?.value

        #expect(asked.all == ["Ooth", "Ooth"])
        #expect(subject.viewModel.searchResults?.map(\.row.title) == ["Garden"])
    }

    @Test func `words typed are searched for even if the list is thought to be out of sight`() async throws {
        let subject = try await makeTestSubject()
        subject.search.sleep = { _ in }
        subject.isOnScreen = { false }

        subject.viewModel.query = "hull"
        await subject.searchTask?.value

        #expect(subject.viewModel.searchResults?.map(\.row.title) == ["Boat"])
    }
}
