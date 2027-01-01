import Foundation
import HearthDomain
@testable import HearthUI
import Testing

/// What a Mac's window adds: the user's row at the foot of the chat list, the row that opens the scheduled tasks, and
/// the project a chat that has not begun is put in.
@MainActor
struct MacWindowTests {
    /// What the chat list asked of the coordinator.
    @MainActor
    final class Recorder: SidebarPresenterDelegate {
        private(set) var taskRequestCount = 0
        private(set) var newProjectRequestCount = 0

        func sidebarPresenter(_ presenter: SidebarPresenter, didSelect id: Conversation.ID, at messageID: Message.ID?) {}
        func sidebarPresenter(_ presenter: SidebarPresenter, willDelete id: Conversation.ID) async {}
        func sidebarPresenter(_ presenter: SidebarPresenter, didDelete id: Conversation.ID) {}
        func sidebarPresenter(_ presenter: SidebarPresenter, didRename id: Conversation.ID, to title: String) {}
        func sidebarPresenter(_ presenter: SidebarPresenter, didRequestNewChatIn projectID: Project.ID?) {}
        func sidebarPresenterDidRequestSettings(_ presenter: SidebarPresenter) {}
        func sidebarPresenter(_ presenter: SidebarPresenter, didRequestEditing projectID: Project.ID) {}
        func sidebarPresenter(_ presenter: SidebarPresenter, didRequestProjectFor id: Conversation.ID) {}

        func sidebarPresenterDidRequestTasks(_ presenter: SidebarPresenter) {
            taskRequestCount += 1
        }

        func sidebarPresenterDidRequestNewProject(_ presenter: SidebarPresenter) {
            newProjectRequestCount += 1
        }
    }

    private func makeSidebarPresenter(settings: ServerSettings = ServerSettings()) -> SidebarPresenter {
        SidebarPresenter(
            conversationStore: PresenterFixtures.conversationStore(),
            projectStore: PresenterFixtures.projectStore(),
            modelStore: ModelStore(fetchModels: { _ in [] }),
            settingsStore: PresenterFixtures.settingsStore(settings),
            selectedConversationID: { Conversation().id },
            now: { Date() }
        )
    }

    // MARK: The user's row

    /// The names given, and the letter and the name the row should show for them.
    struct NameExample: Sendable {
        let profile: UserProfile
        let initial: String
        let name: String
    }

    @Test(arguments: [
        NameExample(profile: UserProfile(fullName: "Ada Lovelace", nickname: "ada"), initial: "A", name: "ada"),
        NameExample(profile: UserProfile(fullName: "grace hopper"), initial: "G", name: "grace hopper"),
        NameExample(profile: UserProfile(nickname: "Émile"), initial: "É", name: "Émile")
    ])
    func `the badge holds the first letter of the nickname or else of the full name`(example: NameExample) {
        let subject = AccountRowViewConfiguration(profile: example.profile)

        #expect(subject.initial == example.initial)
        #expect(subject.name == example.name)
    }

    @Test func `with no name the badge has no letter and the row no name`() {
        let subject = AccountRowViewConfiguration(profile: UserProfile(fullName: "  ", nickname: ""))

        #expect(subject.initial.isEmpty)
        #expect(subject.name == nil)
    }

    // MARK: The chat list's rows

    @Test func `the scheduled tasks row asks the coordinator for the tasks page`() {
        let recorder = Recorder()
        let subject = makeSidebarPresenter()
        subject.delegate = recorder

        subject.tasksAction()

        #expect(recorder.taskRequestCount == 1)
    }

    @Test func `with no project the projects row asks for a new one`() {
        let recorder = Recorder()
        let subject = makeSidebarPresenter()
        subject.delegate = recorder

        #expect(!subject.hasProjects)
        subject.newProjectAction()

        #expect(recorder.newProjectRequestCount == 1)
    }

    // MARK: A new chat's project

    @Test func `a chat that has not begun is put in the chosen project and taken out again`() async {
        let project = Project(name: "Garden")
        let subject = PresenterFixtures.chatPresenter()
        subject.viewModel.draft = "When to plant tomatoes?"
        let id = subject.viewModel.conversation.id

        await subject.chooseProjectAction(project.id)

        #expect(subject.viewModel.conversation.projectID == project.id)
        // The same chat, with what was being written still in it.
        #expect(subject.viewModel.conversation.id == id)
        #expect(subject.viewModel.draft == "When to plant tomatoes?")

        await subject.chooseProjectAction(nil)

        #expect(subject.viewModel.conversation.projectID == nil)
        #expect(subject.viewModel.error == nil)
    }

    @Test func `a chat that has begun keeps its project`() async throws {
        let project = Project(name: "Garden")
        let begun = Conversation(title: "Tomatoes", messages: [Message(role: .user, text: "When to plant tomatoes?")])
        let store = PresenterFixtures.conversationStore([begun])
        try await store.load()
        let subject = PresenterFixtures.chatPresenter(conversationStore: store)
        await subject.selectConversationAction(begun.id)

        await subject.chooseProjectAction(project.id)

        #expect(subject.viewModel.conversation.projectID == nil)
        #expect(store.conversation(for: begun.id)?.projectID == nil)
    }
}
