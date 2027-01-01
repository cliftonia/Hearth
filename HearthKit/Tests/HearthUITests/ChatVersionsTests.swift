import Foundation
import HearthDomain
@testable import HearthUI
import Testing

/// Editing a sent message keeps what it replaces as another version of the chat, which can be stepped back to.
@MainActor
struct ChatVersionsTests {
    private static let garden = Conversation(title: "Garden", messages: [
        Message(role: .user, text: "Tomatoes?", createdAt: Date(timeIntervalSince1970: 1_700_000_000)),
        Message(role: .assistant, text: "Plant them in spring.", createdAt: Date(timeIntervalSince1970: 1_700_000_001))
    ])

    /// The chat presenter open on the garden chat, over a model that replies at once.
    private func makeTestSubject(_ fixture: ChatSummaryTests.Fixture) async throws -> ChatPresenter {
        let subject = try await fixture.makeTestSubject()
        try await fixture.conversationStore.save(Self.garden)
        subject.viewModel.conversation = Self.garden
        return subject
    }

    /// The garden chat with its question edited and answered again.
    private func makeEditedSubject(_ fixture: ChatSummaryTests.Fixture) async throws -> ChatPresenter {
        let subject = try await makeTestSubject(fixture)
        subject.editAction(Self.garden.messages[0].id)
        subject.viewModel.draft = "Basil?"
        await subject.sendAction()
        return subject
    }

    private func place(of index: Int, in subject: ChatPresenter) -> String? {
        subject.versionPlace(of: subject.viewModel.conversation.messages[index].id).map { "\($0.index + 1)/\($0.count)" }
    }

    @Test func `editing a message keeps the one it replaces, and its reply, as the first of two versions`() async throws {
        let fixture = ChatSummaryTests.Fixture()
        let subject = try await makeEditedSubject(fixture)

        let conversation = subject.viewModel.conversation
        #expect(conversation.messages.map(\.text) == ["Basil?", "A reply."])
        #expect(conversation.branches.map(\.messages) == [Self.garden.messages])
        #expect(place(of: 0, in: subject) == "2/2")
        #expect(place(of: 1, in: subject) == nil)
        #expect(fixture.conversationStore.conversation(for: conversation.id)?.branches == conversation.branches)
        #expect(subject.viewModel.editingMessageID == nil)
    }

    @Test func `asking again keeps the reply's earlier attempt and leaves the versions of the chat alone`() async throws {
        let fixture = ChatSummaryTests.Fixture()
        let subject = try await makeEditedSubject(fixture)

        await subject.regenerateAction()

        let conversation = subject.viewModel.conversation
        #expect(conversation.messages.map(\.text) == ["Basil?", "A reply."])
        #expect(conversation.messages.last?.versionCount == 2)
        #expect(conversation.branches.map(\.messages) == [Self.garden.messages])
        #expect(place(of: 0, in: subject) == "2/2")

        // The reply's own attempts leave with its version of the chat, and come back with it.
        await subject.switchVersionAction(at: conversation.messages[0].id, by: -1)
        #expect(subject.viewModel.conversation.messages == Self.garden.messages)
        await subject.switchVersionAction(at: Self.garden.messages[0].id, by: 1)
        #expect(subject.viewModel.conversation.messages == conversation.messages)
        #expect(subject.viewModel.conversation.messages.last?.allVersions.count == 2)
    }

    @Test func `stepping to the other version swaps the thread, clears the suggestions and saves the chat`() async throws {
        let fixture = ChatSummaryTests.Fixture()
        let subject = try await makeEditedSubject(fixture)
        let edited = subject.viewModel.conversation.messages
        subject.viewModel.followUps = ["And oregano?"]

        await subject.switchVersionAction(at: edited[0].id, by: -1)

        let conversation = subject.viewModel.conversation
        #expect(conversation.messages == Self.garden.messages)
        #expect(conversation.branches.map(\.messages) == [edited])
        #expect(place(of: 0, in: subject) == "1/2")
        #expect(subject.viewModel.followUps.isEmpty)
        #expect(fixture.conversationStore.conversation(for: conversation.id)?.messages == Self.garden.messages)
        #expect(fixture.conversationStore.conversation(for: conversation.id)?.branches == conversation.branches)

        await subject.switchVersionAction(at: Self.garden.messages[0].id, by: 1)
        #expect(subject.viewModel.conversation.messages == edited)
    }

    @Test func `nothing is stepped to while a message is being edited`() async throws {
        let subject = try await makeEditedSubject(ChatSummaryTests.Fixture())
        let edited = subject.viewModel.conversation
        subject.editAction(edited.messages[0].id)

        await subject.switchVersionAction(at: edited.messages[0].id, by: -1)

        #expect(!subject.canSwitchVersion)
        #expect(subject.viewModel.conversation == edited)
    }

    @Test func `nothing is stepped to while a reply is being written`() async throws {
        let edited = try await makeEditedSubject(ChatSummaryTests.Fixture()).viewModel.conversation
        // Over a model whose first reply never finishes of its own accord.
        let subject = ChatTurnOrderTests.Fixture().makeTestSubject()
        subject.viewModel.conversation = edited
        let written = Task { await subject.submit(Message(role: .user, text: "And mint?")) }
        for _ in 0..<400 where subject.viewModel.conversation.messages.last?.text != "Half a" {
            try? await Task.sleep(for: .milliseconds(10))
        }

        await subject.switchVersionAction(at: edited.messages[0].id, by: -1)

        #expect(subject.viewModel.isStreaming)
        #expect(!subject.canSwitchVersion)
        #expect(subject.viewModel.conversation.messages.map(\.text) == ["Basil?", "A reply.", "And mint?", "Half a"])
        await subject.stopAction()
        await written.value
    }

    @Test func `a summary asked for before its version was left is kept once that version is back`() async throws {
        let fixture = ChatSummaryTests.Fixture()
        let subject = try await fixture.makeTestSubject()
        fixture.script.hold()
        await subject.submit(Message(role: .user, text: "Next"))
        let summary = try #require(subject.summaryTasks[fixture.long.id])
        subject.editAction(fixture.long.messages[2].id)
        subject.viewModel.draft = "Something else"
        await subject.sendAction()

        await subject.switchVersionAction(at: subject.viewModel.conversation.messages[2].id, by: -1)
        fixture.script.release()
        await summary.value

        // The messages before the checkpoint are the very ones that were summarised.
        #expect(subject.viewModel.conversation.messages.count == 32)
        #expect(subject.viewModel.conversation.messages[24].contextSummary == "Goal\nA trip.")
        #expect(fixture.savedSummaries.compactMap { $0 } == ["Goal\nA trip."])
        #expect(subject.viewModel.conversation.branches.flatMap(\.messages).allSatisfy { $0.contextSummary == nil })
    }
}
