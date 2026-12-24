import Foundation
import HearthDomain
@testable import HearthUI
import Testing

/// What happens when one thing is asked of the chat while another is under way: a spoken turn during a reply,
/// sending while dictating, and which chat is open as a reply is written.
@MainActor
struct ChatTurnOrderTests {
    /// What the recogniser is still to say, safely across tasks.
    final class Dictation: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: AsyncStream<DictationUpdate>.Continuation?

        var provider: DictationProvider {
            DictationProvider(requestAuthorization: { true }, start: { self.start() }, stop: { self.stop() })
        }

        func hear(_ text: String) {
            _ = lock.withLock { continuation?.yield(DictationUpdate(text: text, isFinal: false)) }
        }

        private func start() -> AsyncStream<DictationUpdate> {
            let (updates, continuation) = AsyncStream.makeStream(of: DictationUpdate.self)
            lock.withLock { self.continuation = continuation }
            return updates
        }

        /// The last words arrive as listening ends, as they do from the recogniser.
        private func stop() {
            lock.withLock {
                continuation?.yield(DictationUpdate(text: "Hello there", isFinal: true))
                continuation?.finish()
                continuation = nil
            }
        }
    }

    /// The chat presenter over a model whose first reply never finishes of its own accord.
    @MainActor
    final class Fixture {
        nonisolated static let model = ChatModel(id: ChatModel.ID("gemma4:latest"))

        let dictation = Dictation()
        let conversationStore = PresenterFixtures.conversationStore()

        func makeTestSubject() -> ChatPresenter {
            let asked = ChatResearchTests.Counter()
            let chat = ChatDataProvider(
                fetchModels: { _ in [] },
                streamChat: { _, _ in
                    asked.increment()
                    let isFirst = asked.value == 1
                    return AsyncThrowingStream { continuation in
                        continuation.yield(.text(isFirst ? "Half a" : "A whole reply."))
                        if !isFirst {
                            continuation.finish()
                        }
                    }
                },
                complete: { _, _ in "" }
            )
            let settings = ServerSettings(ollamaAddress: "https://ollama.example", isFollowUpsEnabled: false)
            let subject = ChatPresenter(dependencies: ChatPresenter.Dependencies(
                chat: ChatInteractor(chat: chat, search: SearchDataProvider { _, _ in [] }),
                speech: PresenterFixtures.speech,
                image: PresenterFixtures.image,
                research: PresenterFixtures.research,
                dictation: dictation.provider,
                notifications: NotificationsFixture(permission: .denied).provider,
                photoLibrary: PresenterFixtures.photoLibrary,
                settingsStore: PresenterFixtures.settingsStore(settings),
                modelStore: ModelStore(fetchModels: { _ in [Fixture.model] }),
                conversationStore: conversationStore,
                memoryStore: PresenterFixtures.memoryStore(),
                projectStore: PresenterFixtures.projectStore(),
                cloudUsageStore: PresenterFixtures.cloudUsageStore(),
                isLocked: { false },
                isOnScreen: { true },
                announce: { _ in },
                isVoiceOverRunning: { false },
                isSyncOn: { false }
            ))
            subject.viewModel.selectedModel = Self.model
            return subject
        }
    }

    /// Waits, for a few seconds at most, until something that happens on another task has happened.
    private func wait(until condition: () -> Bool) async {
        for _ in 0..<400 where !condition() {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    @Test func `words spoken while a reply is being written stop it, keep what arrived, and are answered after it`() async {
        let fixture = Fixture()
        let subject = fixture.makeTestSubject()
        let written = Task { await subject.submit(Message(role: .user, text: "One")) }
        await wait { subject.viewModel.conversation.messages.last?.text == "Half a" }

        await subject.submit(text: "Two", style: .voice) { _ in }
        await written.value

        #expect(subject.viewModel.conversation.messages.map(\.text) == ["One", "Half a", "Two", "A whole reply."])
        #expect(fixture.conversationStore.conversation(for: subject.viewModel.conversation.id)?.messages.count == 4)
        #expect(!subject.viewModel.isStreaming)
    }

    @Test func `a reply being written when another chat is opened is saved with the chat that was left`() async {
        let fixture = Fixture()
        let subject = fixture.makeTestSubject()
        let left = subject.viewModel.conversation.id
        let written = Task { await subject.submit(Message(role: .user, text: "One")) }
        await wait { subject.viewModel.conversation.messages.last?.text == "Half a" }

        await subject.newChatAction()
        await written.value

        #expect(fixture.conversationStore.conversation(for: left)?.messages.map(\.text) == ["One", "Half a"])
        #expect(subject.viewModel.conversation.id != left)
        #expect(subject.viewModel.conversation.messages.isEmpty)
        #expect(!subject.viewModel.isStreaming)
    }

    @Test func `a picture another attempt was to replace is put back in the chat that was left, not the open one`() async throws {
        let fixture = Fixture()
        let subject = fixture.makeTestSubject()
        let left = Conversation(title: "Cat", messages: [Message(role: .user, text: "A cat")])
        try await fixture.conversationStore.save(left)
        let picture = Message(role: .assistant, text: "A cat", imagesJPEG: [Data([1, 2, 3])])
        subject.viewModel.conversation = subject.viewModel.conversation.updating(messages: [Message(role: .user, text: "Elsewhere")])
        let open = subject.viewModel.conversation

        await subject.restore(picture, in: left.id)

        #expect(fixture.conversationStore.conversation(for: left.id)?.messages.map(\.id) == [left.messages[0].id, picture.id])
        #expect(subject.viewModel.conversation == open)
        #expect(fixture.conversationStore.conversation(for: open.id) == nil)
    }

    @Test func `sending while dictating sends the last words heard and leaves the composer empty`() async {
        let fixture = Fixture()
        let subject = fixture.makeTestSubject()
        await subject.dictationAction()
        fixture.dictation.hear("Hello")
        await wait { subject.viewModel.draft == "Hello" }

        let sent = Task { await subject.sendAction() }
        await wait { subject.viewModel.conversation.messages.last?.text == "Half a" }
        await subject.stopAction()
        await sent.value

        #expect(subject.viewModel.conversation.messages.first?.text == "Hello there")
        #expect(subject.viewModel.draft.isEmpty)
        #expect(!subject.viewModel.isDictating)
    }

    @Test func `the open chat's identifier changes when another chat is opened, and not as a reply is written`() async {
        let subject = Fixture().makeTestSubject()
        let first = subject.viewModel.conversationID
        #expect(first == subject.viewModel.conversation.id)

        subject.viewModel.conversation = subject.viewModel.conversation.updating(messages: [Message(role: .user, text: "One")])
        #expect(subject.viewModel.conversationID == first)

        await subject.newChatAction()
        #expect(subject.viewModel.conversationID != first)
        #expect(subject.viewModel.conversationID == subject.viewModel.conversation.id)
    }
}
