import Foundation
import HearthDomain
@testable import HearthUI
import Testing

/// How the chat reads what is saved on the device as it appears, and before a background sync.
@MainActor
struct ChatLoadingTests {
    private struct Unreadable: Error {}

    private let project = Project(name: "Garden")
    private let memory = Memory(id: Memory.ID("m1"), text: "Likes tea", isFromUser: true, createdAt: Date(), updatedAt: Date())

    /// A chat presenter whose conversations cannot be read, while its projects and memories can.
    private func makeTestSubject() -> ChatPresenter {
        let project = project
        let memory = memory
        let conversations = ConversationStore(provider: ConversationDataProvider(
            loadAll: { throw Unreadable() },
            save: { _ in },
            delete: { _ in },
            deleteAll: {}
        ))
        let projects = ProjectStore(provider: ProjectDataProvider(loadAll: { [project] }, save: { _ in }, delete: { _ in }, deleteAll: {}))
        let memories = MemoryStore(provider: MemoryDataProvider(load: { [memory] }, save: { _ in }))
        var dependencies = PresenterFixtures.chatDependencies()
        dependencies.conversationStore = conversations
        dependencies.memoryStore = memories
        dependencies.projectStore = projects
        return ChatPresenter(dependencies: dependencies)
    }

    @Test func `sending with no model chosen keeps what was written`() async {
        let subject = PresenterFixtures.chatPresenter()
        subject.viewModel.draft = "A long question"

        await subject.sendAction()

        #expect(subject.viewModel.draft == "A long question")
        #expect(subject.viewModel.conversation.messages.isEmpty)
        #expect(subject.viewModel.error != nil)
    }

    @Test func `saved data that cannot be read stops nothing else being read`() async {
        let subject = makeTestSubject()

        await subject.loadSavedData()

        #expect(subject.dependencies.conversationStore.conversations.isEmpty)
        #expect(subject.dependencies.projectStore.projects.map(\.name) == ["Garden"])
        #expect(subject.dependencies.memoryStore.memories.map(\.text) == ["Likes tea"])
    }

    @Test func `the chats and the projects are each said to be read only when they could be`() async {
        let subject = makeTestSubject()
        var read: [String] = []
        subject.onChatsLoaded = { read.append("chats") }
        subject.onProjectsLoaded = { read.append("projects") }

        await subject.loadSavedData()
        #expect(read == ["projects"])

        let whole = PresenterFixtures.chatPresenter()
        whole.onChatsLoaded = { read.append("chats") }
        await whole.loadSavedData()
        #expect(read == ["projects", "chats"])
    }

    @Test func `the chat still says it has loaded when part of what is saved cannot be read`() async {
        let subject = makeTestSubject()
        var loadedCount = 0
        var wasComplete: Bool?
        subject.onStoresLoaded = { isComplete in
            loadedCount += 1
            wasComplete = isComplete
        }

        await subject.loadAction()

        #expect(loadedCount == 1)
        // It is told that the reading was not whole, which is what keeps sync from beginning.
        #expect(wasComplete == false)
        #expect(subject.dependencies.projectStore.projects.count == 1)
    }

    @Test func `projects of which some could not be read are shown, are not said to be read, and the reading is not whole`() async {
        let project = project
        var dependencies = PresenterFixtures.chatDependencies()
        dependencies.projectStore = ProjectStore(provider: ProjectDataProvider(
            loadAll: { throw ProjectsNotAllReadError(read: [project]) }, save: { _ in }, delete: { _ in }, deleteAll: {}
        ))
        let subject = ChatPresenter(dependencies: dependencies)
        var read: [String] = []
        subject.onChatsLoaded = { read.append("chats") }
        subject.onProjectsLoaded = { read.append("projects") }

        let isComplete = await subject.loadSavedData()

        #expect(!isComplete)
        #expect(subject.dependencies.projectStore.projects == [project])
        // Searching by meaning lets go of no file while the projects are not known to be all there.
        #expect(read == ["chats"])
        #expect(await PresenterFixtures.chatPresenter().loadSavedData())
    }
}
