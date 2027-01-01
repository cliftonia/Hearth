import Foundation
import HearthDomain
@testable import HearthUI
import Testing
import UIKit

/// What becomes of a bookmark made while a turn is under way that then fails or comes to nothing, and of a
/// bookmarked picture that is asked for again.
@MainActor
struct ChatBookmarkTurnTests {
    /// A model whose replies wait to be ended by the test, safely across tasks.
    final class Gate: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: AsyncThrowingStream<ChatDelta, any Error>.Continuation?

        /// Whether a reply has been asked for and not yet ended.
        var isAsked: Bool { lock.withLock { continuation != nil } }

        func stream() -> AsyncThrowingStream<ChatDelta, any Error> {
            let made = AsyncThrowingStream.makeStream(of: ChatDelta.self, throwing: (any Error).self)
            lock.withLock { continuation = made.continuation }
            return made.stream
        }

        /// Ends the reply with nothing written, or as a failure.
        func end(throwing error: (any Error)? = nil) {
            lock.withLock {
                continuation?.finish(throwing: error)
                continuation = nil
            }
        }
    }

    private static let garden = Conversation(title: "Garden", messages: [
        Message(role: .user, text: "Tomatoes?", createdAt: Date(timeIntervalSince1970: 1_700_000_000)),
        Message(role: .assistant, text: "Plant them in spring.", createdAt: Date(timeIntervalSince1970: 1_700_000_001))
    ])

    private let gate = Gate()
    private let conversationStore = PresenterFixtures.conversationStore()

    /// The chat presenter open on the given chat, over the gated model and a picture server that draws at once.
    private func makeTestSubject(_ conversation: Conversation = garden) async throws -> ChatPresenter {
        let gate = gate
        let chat = ChatDataProvider(fetchModels: { _ in [] }, streamChat: { _, _ in gate.stream() }, complete: { _, _ in "" })
        let png = try #require(UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { _ in }.pngData())
        var dependencies = PresenterFixtures.chatDependencies()
        dependencies.chat = ChatInteractor(chat: chat, search: SearchDataProvider { _, _ in [] })
        let capabilities = ImageCapabilities(models: ImageModelKind.allCases)
        dependencies.image = ImageInteractor(provider: ImageDataProvider(fetchCapabilities: { _ in capabilities }, render: { _, _, _, _ in png }))
        dependencies.settingsStore = PresenterFixtures.settingsStore(
            ServerSettings(ollamaAddress: "https://ollama.example", imageAddress: "https://pictures.example", isFollowUpsEnabled: false)
        )
        dependencies.conversationStore = conversationStore
        let subject = ChatPresenter(dependencies: dependencies)
        try await conversationStore.save(conversation)
        subject.viewModel.conversation = conversation
        subject.viewModel.selectedModel = ChatModel(id: ChatModel.ID("gemma4:latest"))
        return subject
    }

    /// Waits until the model has been asked and its reply is in the chat.
    private func waitForTurn(of subject: ChatPresenter) async {
        for _ in 0..<400 where !(gate.isAsked && subject.viewModel.isStreaming) {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    @Test func `a bookmark made during a turn that fails is saved with the chat`() async throws {
        let subject = try await makeTestSubject()
        let turn = Task { await subject.submit(Message(role: .user, text: "And basil?")) }
        await waitForTurn(of: subject)

        await subject.toggleBookmarkAction(Self.garden.messages[0].id)
        gate.end(throwing: PresenterFixtures.Unreachable())
        await turn.value

        let kept = try #require(conversationStore.conversation(for: Self.garden.id))
        #expect(subject.viewModel.error != nil)
        #expect(kept.messages.map(\.text) == ["Tomatoes?", "Plant them in spring.", "And basil?"])
        #expect(kept.messages.map(\.isBookmarked) == [true, false, false])
    }

    @Test func `bookmarks made while a reply is asked for again are saved when the new attempt comes to nothing`() async throws {
        let subject = try await makeTestSubject()
        let turn = Task { await subject.regenerateAction() }
        await waitForTurn(of: subject)
        let attempt = try #require(subject.viewModel.conversation.messages.last)

        await subject.toggleBookmarkAction(Self.garden.messages[0].id)
        await subject.toggleBookmarkAction(attempt.id)
        gate.end()
        await turn.value

        let kept = try #require(conversationStore.conversation(for: Self.garden.id))
        #expect(kept.messages.map(\.text) == ["Tomatoes?", "Plant them in spring."])
        #expect(kept.messages.map(\.versionCount) == [1, 1])
        #expect(kept.messages.map(\.isBookmarked) == [true, true])
    }

    @Test func `a bookmarked picture is still the bookmarked one when it is asked for again`() async throws {
        let marked = Date(timeIntervalSince1970: 1_700_000_100)
        let drawing = Conversation(title: "Mug", messages: [
            Message(role: .user, text: "A red mug", createdAt: Date(timeIntervalSince1970: 1_700_000_000)),
            Message(role: .assistant, text: "Made.", imagesJPEG: [Data([0xFF, 0xD8])], bookmarkedAt: marked)
        ])
        let subject = try await makeTestSubject(drawing)

        await subject.regenerateAction()

        let kept = try #require(conversationStore.conversation(for: drawing.id))
        #expect(kept.messages.count == 2 && kept.messages[1].id != drawing.messages[1].id)
        #expect(kept.messages[1].isPicture && kept.messages[1].imagesJPEG != drawing.messages[1].imagesJPEG)
        #expect(kept.messages.map(\.bookmarkedAt) == [nil, marked])
    }
}
