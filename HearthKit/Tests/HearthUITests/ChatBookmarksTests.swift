import Foundation
import HearthDomain
@testable import HearthUI
import Testing

/// Bookmarking messages of the open chat, listing them, going back to one, and what becomes of a bookmark as
/// messages are edited and replies asked for again.
@MainActor
struct ChatBookmarksTests {
    private static let garden = Conversation(title: "Garden", messages: [
        Message(role: .user, text: "Tomatoes?", createdAt: Date(timeIntervalSince1970: 1_700_000_000)),
        Message(role: .assistant, text: "Plant them in spring.", createdAt: Date(timeIntervalSince1970: 1_700_000_001)),
        Message(role: .user, text: "And basil?", createdAt: Date(timeIntervalSince1970: 1_700_000_002)),
        Message(role: .assistant, text: "Beside them.", createdAt: Date(timeIntervalSince1970: 1_700_000_003))
    ])

    /// The chat presenter open on the garden chat, over a model that replies at once.
    private func makeTestSubject(_ fixture: ChatSummaryTests.Fixture) async throws -> ChatPresenter {
        let subject = try await fixture.makeTestSubject()
        try await fixture.conversationStore.save(Self.garden)
        subject.viewModel.conversation = Self.garden
        return subject
    }

    /// The saved copy of the garden chat.
    private func saved(_ fixture: ChatSummaryTests.Fixture) -> Conversation? {
        fixture.conversationStore.conversation(for: Self.garden.id)
    }

    @Test func `a message is bookmarked and the chat saved, and bookmarking it again takes the bookmark away`() async throws {
        let fixture = ChatSummaryTests.Fixture()
        let subject = try await makeTestSubject(fixture)
        let reply = Self.garden.messages[1]

        await subject.toggleBookmarkAction(reply.id)

        #expect(subject.viewModel.conversation.messages.map(\.isBookmarked) == [false, true, false, false])
        #expect(saved(fixture)?.messages[1].isBookmarked == true)
        #expect(saved(fixture)?.updatedAt == Self.garden.updatedAt)

        await subject.toggleBookmarkAction(reply.id)

        #expect(subject.viewModel.conversation.messages == Self.garden.messages)
        #expect(saved(fixture)?.messages == Self.garden.messages)
    }

    @Test func `the list holds the bookmarked messages in the order of the chat, and opens only when there is one`() async throws {
        let subject = try await makeTestSubject(ChatSummaryTests.Fixture())

        subject.bookmarksAction()
        #expect(subject.bookmarks.isEmpty)
        #expect(!subject.viewModel.isBookmarksPresented)

        await subject.toggleBookmarkAction(Self.garden.messages[3].id)
        await subject.toggleBookmarkAction(Self.garden.messages[0].id)
        subject.bookmarksAction()

        #expect(subject.bookmarks.map(\.text) == ["Tomatoes?", "Beside them."])
        #expect(subject.viewModel.isBookmarksPresented)
    }

    @Test func `choosing a bookmark closes the list and asks for its message to be scrolled to, once`() async throws {
        let subject = try await makeTestSubject(ChatSummaryTests.Fixture())
        let question = Self.garden.messages[0]
        await subject.toggleBookmarkAction(question.id)
        subject.bookmarksAction()

        subject.showBookmarkAction(question.id)

        #expect(!subject.viewModel.isBookmarksPresented)
        #expect(subject.viewModel.scrollRequestID == question.id)
        #expect(subject.takeScrollRequest() == question.id)
        #expect(subject.takeScrollRequest() == nil)
        #expect(subject.viewModel.scrollRequestID == nil)

        // A message that is no longer in the thread is not asked for.
        subject.showBookmarkAction(Message.ID(UUID()))
        #expect(subject.viewModel.scrollRequestID == nil)
    }

    @Test func `taking the last bookmark away from the list closes it`() async throws {
        let subject = try await makeTestSubject(ChatSummaryTests.Fixture())
        await subject.toggleBookmarkAction(Self.garden.messages[0].id)
        await subject.toggleBookmarkAction(Self.garden.messages[1].id)
        subject.bookmarksAction()

        await subject.toggleBookmarkAction(Self.garden.messages[0].id)
        #expect(subject.viewModel.isBookmarksPresented)

        await subject.toggleBookmarkAction(Self.garden.messages[1].id)
        #expect(!subject.viewModel.isBookmarksPresented)
        #expect(subject.bookmarks.isEmpty)
    }

    @Test func `the list closes when another chat is opened, and when another device takes the last bookmark away`() async throws {
        let fixture = ChatSummaryTests.Fixture()
        let subject = try await makeTestSubject(fixture)
        await subject.toggleBookmarkAction(Self.garden.messages[0].id)
        await subject.toggleBookmarkAction(Self.garden.messages[1].id)
        subject.bookmarksAction()

        // Another device took one away: there is still one to list.
        try await fixture.conversationStore.applyRemote(try #require(saved(fixture)).replacing(Self.garden.messages[0]))
        await subject.conversationsChangedRemotely([Self.garden.id])
        #expect(subject.viewModel.isBookmarksPresented && subject.bookmarks.map(\.id) == [Self.garden.messages[1].id])

        try await fixture.conversationStore.applyRemote(try #require(saved(fixture)).replacing(Self.garden.messages[1]))
        await subject.conversationsChangedRemotely([Self.garden.id])
        #expect(!subject.viewModel.isBookmarksPresented)

        await subject.toggleBookmarkAction(Self.garden.messages[0].id)
        subject.bookmarksAction()
        await subject.selectConversationAction(fixture.long.id)
        #expect(!subject.viewModel.isBookmarksPresented)
    }

    @Test func `the list shows a message's words on one line, and for one without words its picture or its file's name`() async throws {
        let subject = try await makeTestSubject(ChatSummaryTests.Fixture())
        let file = AttachedDocument(name: "tides.txt", text: "06:12 1.8 m")

        #expect(subject.bookmarkSnippet(of: Message(role: .assistant, text: "First.\n\nSecond.")) == "First. Second.")
        #expect(subject.bookmarkSnippet(of: Message(role: .assistant, text: "## Plan\n- **Water** the `beds`")) == "Plan Water the beds")
        #expect(subject.bookmarkSnippet(of: Message(role: .user, text: "", imagesJPEG: [Data([0xFF])], documents: [file])) == Strings.picture)
        #expect(subject.bookmarkSnippet(of: Message(role: .user, text: "", documents: [file])) == "tides.txt")
        #expect(subject.bookmarkSnippet(of: Message(role: .user, text: "Read this", documents: [file])) == "Read this")
    }

    @Test func `a bookmark stays with the message that was edited, and is listed again when its version is shown`() async throws {
        let fixture = ChatSummaryTests.Fixture()
        let subject = try await makeTestSubject(fixture)
        let question = Self.garden.messages[2]
        await subject.toggleBookmarkAction(question.id)

        subject.editAction(question.id)
        subject.viewModel.draft = "And mint?"
        await subject.sendAction()

        let edited = subject.viewModel.conversation
        #expect(edited.messages.map(\.text) == ["Tomatoes?", "Plant them in spring.", "And mint?", "A reply."])
        #expect(subject.bookmarks.isEmpty)
        #expect(edited.branches.first?.messages.map(\.isBookmarked) == [true, false])
        #expect(saved(fixture)?.branches == edited.branches)

        await subject.switchVersionAction(at: edited.messages[2].id, by: -1)

        #expect(subject.bookmarks.map(\.id) == [question.id])
        #expect(subject.viewModel.conversation.branches.flatMap(\.messages).allSatisfy { !$0.isBookmarked })
    }

    @Test func `a bookmarked reply is still the bookmarked one when it is asked for again and its versions are stepped through`() async throws {
        let fixture = ChatSummaryTests.Fixture()
        let subject = try await makeTestSubject(fixture)
        await subject.toggleBookmarkAction(Self.garden.messages[3].id)

        await subject.regenerateAction()

        let again = subject.viewModel.conversation.messages
        #expect(again.map(\.text) == ["Tomatoes?", "Plant them in spring.", "And basil?", "A reply."])
        #expect(again.map(\.isBookmarked) == [false, false, false, true])
        #expect(saved(fixture)?.messages.map(\.isBookmarked) == [false, false, false, true])

        await subject.stepReplyVersionAction(of: again[3].id, by: -1)

        let stepped = subject.viewModel.conversation.messages
        #expect(stepped.map(\.text) == ["Tomatoes?", "Plant them in spring.", "And basil?", "Beside them."])
        #expect(subject.bookmarks.map(\.id) == [again[3].id])
    }

    @Test func `a bookmark made while a reply is being written is saved with the chat when the reply ends`() async throws {
        // Over a model whose first reply never finishes of its own accord.
        let fixture = ChatTurnOrderTests.Fixture()
        let subject = fixture.makeTestSubject()
        subject.viewModel.conversation = Self.garden
        let written = Task { await subject.submit(Message(role: .user, text: "And mint?")) }
        for _ in 0..<400 where subject.viewModel.conversation.messages.last?.text != "Half a" {
            try? await Task.sleep(for: .milliseconds(10))
        }
        let reply = try #require(subject.viewModel.conversation.messages.last)

        await subject.toggleBookmarkAction(reply.id)
        await subject.toggleBookmarkAction(Self.garden.messages[0].id)
        await subject.stopAction()
        await written.value

        let kept = try #require(fixture.conversationStore.conversation(for: Self.garden.id))
        #expect(kept.messages.map(\.text) == ["Tomatoes?", "Plant them in spring.", "And basil?", "Beside them.", "And mint?", "Half a"])
        #expect(kept.messages.filter(\.isBookmarked).map(\.id) == [Self.garden.messages[0].id, reply.id])
    }
}
