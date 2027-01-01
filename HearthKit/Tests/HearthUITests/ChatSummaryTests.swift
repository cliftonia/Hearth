import Foundation
import HearthDomain
@testable import HearthUI
import Testing

/// Summarising the older turns of a long chat once a reply to it has finished.
@MainActor
struct ChatSummaryTests {
    /// How the model answers when asked for a summary, safely across tasks.
    final class Script: @unchecked Sendable {
        private let lock = NSLock()
        private var isHeld = false
        private var isFailing = false
        private var asked = 0

        /// How many summaries were asked for.
        var askedCount: Int { lock.withLock { asked } }

        /// Keeps every summary from arriving until `release()`.
        func hold() {
            lock.withLock { isHeld = true }
        }

        func release() {
            lock.withLock { isHeld = false }
        }

        func fail() {
            lock.withLock { isFailing = true }
        }

        func answer() async throws -> String {
            lock.withLock { asked += 1 }
            while lock.withLock({ isHeld }) {
                try? await Task.sleep(for: .milliseconds(5))
            }
            if lock.withLock({ isFailing }) {
                throw PresenterFixtures.Unreachable()
            }
            return "Goal\nA trip."
        }
    }

    /// The chat presenter open on a long saved chat, over a model that replies at once.
    @MainActor
    final class Fixture {
        nonisolated static let model = ChatModel(id: ChatModel.ID("gemma4:cloud"), isCloud: true)

        let script = Script()
        let conversationStore = PresenterFixtures.conversationStore()
        /// Thirty messages of about a thousand tokens each.
        let long = Conversation(title: "Long", messages: (0..<30).map { index in
            Message(role: index.isMultiple(of: 2) ? .user : .assistant, text: String(repeating: "a", count: 3000))
        })

        func makeTestSubject() async throws -> ChatPresenter {
            let script = script
            let chat = ChatDataProvider(
                fetchModels: { _ in [] },
                streamChat: { _, _ in
                    AsyncThrowingStream { continuation in
                        continuation.yield(.text("A reply."))
                        continuation.finish()
                    }
                },
                complete: { _, _ in try await script.answer() }
            )
            let settings = ServerSettings(ollamaAddress: "https://ollama.example", isFollowUpsEnabled: false)
            var dependencies = PresenterFixtures.chatDependencies()
            dependencies.chat = ChatInteractor(chat: chat, search: SearchDataProvider { _, _ in [] })
            dependencies.notifications = NotificationsFixture(permission: .denied).provider
            dependencies.settingsStore = PresenterFixtures.settingsStore(settings)
            dependencies.modelStore = ModelStore(fetchModels: { _ in [Fixture.model] })
            dependencies.conversationStore = conversationStore
            let subject = ChatPresenter(dependencies: dependencies)
            try await conversationStore.save(long)
            subject.viewModel.conversation = long
            subject.viewModel.selectedModel = Self.model
            return subject
        }

        /// The summaries kept on the saved chat's messages, in order.
        var savedSummaries: [String?] {
            conversationStore.conversation(for: long.id)?.messages.map(\.contextSummary) ?? []
        }
    }

    @Test func `after a long chat's reply one summary is asked for and kept on the first message still sent`() async throws {
        let fixture = Fixture()
        let subject = try await fixture.makeTestSubject()

        await subject.submit(Message(role: .user, text: "Next"))
        await subject.summaryTasks[fixture.long.id]?.value

        // The question and its reply are kept with seven of the messages before them; the eighth is a reply, so
        // the kept turns begin at the question after it.
        var expected = [String?](repeating: nil, count: 32)
        expected[24] = "Goal\nA trip."
        #expect(fixture.script.askedCount == 1)
        #expect(subject.viewModel.conversation.messages.map(\.contextSummary) == expected)
        #expect(fixture.savedSummaries == expected)
        #expect(subject.viewModel.conversation.messages.map(\.text).suffix(2) == ["Next", "A reply."])
        #expect(subject.summaryTasks.isEmpty)
    }

    @Test func `a summary that cannot be made changes nothing and shows no error`() async throws {
        let fixture = Fixture()
        let subject = try await fixture.makeTestSubject()
        fixture.script.fail()

        await subject.submit(Message(role: .user, text: "Next"))
        await subject.summaryTasks[fixture.long.id]?.value

        #expect(fixture.script.askedCount == 1)
        #expect(fixture.savedSummaries == Array(repeating: nil, count: 32))
        #expect(subject.viewModel.conversation.messages.allSatisfy { $0.contextSummary == nil })
        #expect(subject.viewModel.error == nil)
        #expect(subject.summaryTasks.isEmpty)
    }

    @Test func `a summary that arrives after its message was edited away is dropped`() async throws {
        let fixture = Fixture()
        let subject = try await fixture.makeTestSubject()
        fixture.script.hold()
        await subject.submit(Message(role: .user, text: "Next"))
        let summary = try #require(subject.summaryTasks[fixture.long.id])

        subject.editAction(fixture.long.messages[2].id)
        subject.viewModel.draft = "Something else"
        await subject.sendAction()
        fixture.script.release()
        await summary.value

        #expect(subject.viewModel.conversation.messages.map(\.text).suffix(2) == ["Something else", "A reply."])
        #expect(subject.viewModel.conversation.messages.count == 4)
        #expect(subject.viewModel.conversation.messages.allSatisfy { $0.contextSummary == nil })
        #expect(fixture.savedSummaries == Array(repeating: nil, count: 4))
    }

    @Test func `a second reply while a summary is on its way does not ask for another`() async throws {
        let fixture = Fixture()
        let subject = try await fixture.makeTestSubject()
        fixture.script.hold()
        await subject.submit(Message(role: .user, text: "Next"))
        let summary = try #require(subject.summaryTasks[fixture.long.id])

        await subject.submit(Message(role: .user, text: "And then?"))
        fixture.script.release()
        await summary.value

        #expect(fixture.script.askedCount == 1)
        #expect(subject.viewModel.conversation.messages.count == 34)
        #expect(subject.viewModel.conversation.messages[24].contextSummary == "Goal\nA trip.")
        #expect(fixture.savedSummaries.compactMap { $0 } == ["Goal\nA trip."])
    }

    @Test func `editing a message before the checkpoint drops it, and the chat is sent whole again`() async throws {
        let fixture = Fixture()
        let subject = try await fixture.makeTestSubject()
        await subject.submit(Message(role: .user, text: "Next"))
        await subject.summaryTasks[fixture.long.id]?.value

        subject.editAction(fixture.long.messages[2].id)
        subject.viewModel.draft = "Something else"
        await subject.sendAction()

        #expect(ChatCompactor.checkpointID(in: subject.viewModel.conversation.messages) == nil)
        #expect(subject.viewModel.conversation.messages.count == 4)
    }

    @Test func `using another attempt at a reply the summary covers drops the summary, so the next reply makes a fresh one`() async throws {
        let fixture = Fixture()
        let subject = try await fixture.makeTestSubject()
        await subject.submit(Message(role: .user, text: "Next"))
        await subject.summaryTasks[fixture.long.id]?.value
        let old = fixture.long.messages[1]
        let twice = Message(id: old.id, role: .assistant, text: old.text, otherVersions: [ReplyVersion(text: "Another attempt.")], versionIndex: 1)
        subject.viewModel.conversation = subject.viewModel.conversation.replacing(twice)
        #expect(ChatCompactor.checkpointID(in: subject.viewModel.conversation.messages) != nil)

        subject.viewModel.comparedMessageID = old.id
        await subject.useComparedVersionAction(0)

        #expect(subject.viewModel.conversation.messages[1].text == "Another attempt.")
        #expect(ChatCompactor.checkpointID(in: subject.viewModel.conversation.messages) == nil)
        #expect(fixture.savedSummaries == Array(repeating: nil, count: 32))
    }

    @Test func `a summary on its way when a reply is switched to another attempt is given up`() async throws {
        let fixture = Fixture()
        let subject = try await fixture.makeTestSubject()
        let old = fixture.long.messages[1]
        let twice = Message(id: old.id, role: .assistant, text: old.text, otherVersions: [ReplyVersion(text: "Another attempt.")], versionIndex: 1)
        subject.viewModel.conversation = subject.viewModel.conversation.replacing(twice)
        fixture.script.hold()
        await subject.submit(Message(role: .user, text: "Next"))
        let summary = try #require(subject.summaryTasks[fixture.long.id])

        await subject.selectVersionAction(0, of: old.id)
        fixture.script.release()
        await summary.value

        #expect(subject.viewModel.conversation.messages.allSatisfy { $0.contextSummary == nil })
        #expect(fixture.savedSummaries == Array(repeating: nil, count: 32))
    }

    @Test func `editing the message that carries the summary hands the summary on to the message that takes its place`() async throws {
        let fixture = Fixture()
        let subject = try await fixture.makeTestSubject()
        await subject.submit(Message(role: .user, text: "Next"))
        await subject.summaryTasks[fixture.long.id]?.value

        subject.editAction(fixture.long.messages[24].id)
        subject.viewModel.draft = "Something else"
        await subject.sendAction()

        let messages = subject.viewModel.conversation.messages
        #expect(messages.count == 26 && messages[24].text == "Something else")
        #expect(messages[24].contextSummary == "Goal\nA trip." && messages[24].id != fixture.long.messages[24].id)
        #expect(ChatCompactor.checkpointID(in: messages) == messages[24].id)
        #expect(fixture.savedSummaries.compactMap { $0 } == ["Goal\nA trip."])
    }
}
