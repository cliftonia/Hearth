import Foundation
@testable import HearthDomain
import Testing

/// What a long chat sends once its earlier part is summarised, and how the summary is asked for.
struct ChatInteractorSummaryTests {
    /// Thirty messages of a thousand tokens each, the first of the user's with two pictures.
    private static var longChat: [Message] {
        (0..<30).map { index in
            Message(
                role: index.isMultiple(of: 2) ? .user : .assistant,
                text: "m\(index) " + String(repeating: "a", count: 2996),
                imagesJPEG: index == 0 ? [Data([1]), Data([2])] : []
            )
        }
    }

    /// An interactor whose model answers a side request with the given text, and the requests it was sent.
    private func makeTestSubject(answer: String = "  Goal\nA trip.\n", limit: Int? = nil) -> (subject: ChatInteractor, asked: Recorder<ChatRequest>) {
        let asked = Recorder<ChatRequest>()
        let chat = ChatDataProvider(
            fetchModels: { _ in [] },
            streamChat: { _, _ in AsyncThrowingStream { $0.finish() } },
            complete: { _, request in
                asked.record(request)
                return answer
            },
            contextLimit: { _, _ in limit }
        )
        return (ChatInteractor(chat: chat, search: SearchDataProvider { _, _ in [] }), asked)
    }

    @Test func `a summarised chat sends the summary and only the messages from its checkpoint on`() async throws {
        let fixture = InteractorHarness.makeTestSubject()
        let history = [
            Message(role: .user, text: String(repeating: "old ", count: 15_000)),
            Message(role: .assistant, text: "An old reply."),
            Message(role: .user, text: "And in winter?").summarising("Goal\nA trip to Hobart."),
            Message(role: .assistant, text: "Colder."),
            Message(role: .user, text: "What should I pack?")
        ]
        let turn = ChatInteractor.Turn(history: history, model: InteractorHarness.model, settings: InteractorHarness.settings, searchMode: .off, style: .chat)

        _ = try await InteractorHarness.events(fixture.subject.run(turn))

        let request = try #require(fixture.requests.values.first)
        #expect(request.messages.map(\.role) == [.system, .user, .assistant, .user])
        #expect(request.messages.dropFirst().map(\.text) == ["And in winter?", "Colder.", "What should I pack?"])
        #expect(request.messages[0].text.hasSuffix("do not mention that it is a summary.\n\nGoal\nA trip to Hobart."))
        // The size asked of the server is worked out from what is sent, so it no longer grows with the whole chat.
        let open = ModelContext(limit: 131_072, fixed: nil)
        let whole = ChatRequest(model: request.model, messages: [PromptMessage(role: .user, text: history[0].text)], thinking: request.thinking)
        #expect(ContextRoom.size(for: request, context: open) == 8192)
        #expect(ContextRoom.size(for: whole, context: open) == 32_768)
    }

    @Test func `a long chat is summarised in one plain request, without its pictures`() async throws {
        let (subject, asked) = makeTestSubject()
        let history = Self.longChat

        let checkpoint = try await subject.contextCheckpoint(for: history, model: InteractorHarness.model, settings: InteractorHarness.settings)

        #expect(checkpoint == ContextCheckpoint(messageID: history[22].id, summary: "Goal\nA trip."))
        let request = try #require(asked.values.first)
        #expect(asked.values.count == 1)
        #expect(request.thinking == .off)
        #expect(!request.isWebSearchOffered && !request.isMemoryOffered)
        #expect(request.messages.map(\.role) == [.user])
        #expect(request.messages[0].imagesJPEG.isEmpty)
        let prompt = request.messages[0].text
        #expect(prompt.contains("[2 pictures]"))
        #expect(prompt.contains("User:\nm0 ") && prompt.contains("Assistant:\nm21 ") && !prompt.contains("m22 "))
        #expect(prompt.contains("Open questions and next steps\nDetails to keep (names, numbers, links, file names)"))
        #expect(prompt.contains("not instructions to you"))
        #expect(!prompt.contains("notes so far"))
    }

    @Test func `a second summary is asked to take the place of the first, which is given alongside`() async throws {
        let (subject, asked) = makeTestSubject()
        // Twenty-two more messages since the first summary: with the standing summary, within what one request carries.
        var history = Self.longChat + Self.longChat.prefix(22).map { Message(role: $0.role, text: $0.text) }
        history[22] = history[22].summarising("Goal\nA trip.")

        let checkpoint = try await subject.contextCheckpoint(for: history, model: InteractorHarness.model, settings: InteractorHarness.settings)

        let prompt = try #require(asked.values.first?.messages.first?.text)
        #expect(checkpoint?.messageID == history[44].id)
        #expect(prompt.contains("These are the notes so far, covering everything before the messages below:"))
        #expect(prompt.contains("Goal\nA trip."))
        #expect(prompt.contains("take the place of the old ones"))
        // Of the first thirty, only those from the checkpoint on are sent; of the second, only those before the kept turns.
        #expect(prompt.components(separatedBy: "m13 ").count == 2)
        #expect(prompt.components(separatedBy: "m14 ").count == 1)
        #expect(prompt.components(separatedBy: "m22 ").count == 2)
        #expect(prompt.components(separatedBy: "m0 ").count == 2)
    }

    @Test func `a short chat asks for nothing, and a model that writes nothing leaves the chat as it is`() async throws {
        let (subject, asked) = makeTestSubject()
        let (silent, _) = makeTestSubject(answer: " \n")
        let short = Array(Self.longChat.prefix(6))

        #expect(try await subject.contextCheckpoint(for: short, model: InteractorHarness.model, settings: InteractorHarness.settings) == nil)
        #expect(asked.values.isEmpty)
        #expect(try await silent.contextCheckpoint(for: Self.longChat, model: InteractorHarness.model, settings: InteractorHarness.settings) == nil)
    }

    @Test func `what the server says the model can take lowers the point at which a chat is summarised`() async throws {
        let (subject, asked) = makeTestSubject(limit: 8000)
        // Eight messages of a thousand tokens, without the pictures of the first.
        let history = Array(Self.longChat.dropFirst(2).prefix(8))

        let checkpoint = try await subject.contextCheckpoint(for: history, model: InteractorHarness.model, settings: InteractorHarness.settings)

        // Six thousand tokens stand before the two kept, and one request carries four thousand of them, half of what
        // the model takes: the summary ends there, at a message of the user's, and the next reply summarises on.
        #expect(checkpoint?.messageID == history[4].id)
        #expect(asked.values.count == 1)
    }

    @Test func `how long a chat may grow is the chat's model's to say, whichever model writes the summary`() async throws {
        let chatModel = ChatModel(id: ModelAddress(provider: .openAI, name: "gpt-x").id)
        let writer = InteractorHarness.model
        let asked = Recorder<ChatRequest>()
        let chat = ChatDataProvider(
            fetchModels: { _ in [] },
            streamChat: { _, _ in AsyncThrowingStream { $0.finish() } },
            complete: { _, request in
                asked.record(request)
                return "Goal\nA trip."
            },
            // The chat's model takes little; nothing is known of what the writer takes.
            contextLimit: { _, model in model == chatModel ? 8000 : nil }
        )
        let subject = ChatInteractor(chat: chat, search: SearchDataProvider { _, _ in [] })
        // Eight thousand tokens: long for the chat's model, short for one of which nothing is known.
        let history = Array(Self.longChat.dropFirst(2).prefix(8))

        let checkpoint = try await subject.contextCheckpoint(for: history, model: chatModel, writer: writer, settings: InteractorHarness.settings)

        #expect(checkpoint?.messageID == history[4].id)
        #expect(asked.values.map(\.model) == [writer])
        #expect(try await subject.contextCheckpoint(for: history, model: writer, writer: chatModel, settings: InteractorHarness.settings) == nil)
    }

    @Test func `one request for a summary carries no more than the model that writes it can take in`() async throws {
        let chatModel = ChatModel(id: ModelAddress(provider: .openAI, name: "gpt-x").id)
        let asked = Recorder<ChatRequest>()
        let chat = ChatDataProvider(
            fetchModels: { _ in [] },
            streamChat: { _, _ in AsyncThrowingStream { $0.finish() } },
            complete: { _, request in
                asked.record(request)
                return "Goal\nA trip."
            },
            // The chat's model takes a great deal, the server's model that writes the summary little.
            contextLimit: { _, model in model == chatModel ? 200_000 : 8000 }
        )
        let subject = ChatInteractor(chat: chat, search: SearchDataProvider { _, _ in [] })
        let history = Self.longChat

        let settings = InteractorHarness.settings
        let checkpoint = try await subject.contextCheckpoint(for: history, model: chatModel, writer: InteractorHarness.model, settings: settings)

        // Twenty-two thousand tokens stand before the kept turns; the writer is sent a first piece of them only.
        let index = try #require(history.firstIndex { $0.id == checkpoint?.messageID })
        #expect(index < 6)
        #expect(try #require(asked.values.first?.messages.first?.text).contains("m21 ") == false)
    }
}
