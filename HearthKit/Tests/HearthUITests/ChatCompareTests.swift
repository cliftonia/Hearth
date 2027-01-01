import Foundation
import HearthDomain
@testable import HearthUI
import os
import Testing

/// Asking another model for the last reply, and choosing between the versions of a reply set beside each other.
@MainActor
struct ChatCompareTests {
    /// How the server answers, and what it was asked, safely across tasks.
    struct Server: Sendable {
        var askedModels: [ChatModel.ID] = []
        var isFailing = false
        var isSilent = false
        /// The figures the server gives as a reply ends; `nil` for a server that gives none.
        var statistics: ReplyStatistics?
        /// Whether a reply is left open once written, as one still on its way is.
        var isHanging = false
    }

    /// The chat presenter open on a saved chat of one question and one reply, over a server that offers two models
    /// and answers in the name of whichever it is asked for.
    @MainActor
    final class Fixture {
        nonisolated static let own = ChatModel(id: ChatModel.ID("gemma4:latest"))
        nonisolated static let other = ChatModel(id: ChatModel.ID("qwen3:cloud"), isCloud: true)

        let server = OSAllocatedUnfairLock(initialState: Server())
        let usage = CloudUsageFixture(key: "key")
        let conversationStore = PresenterFixtures.conversationStore()
        let garden = Conversation(title: "Garden", modelID: Fixture.own.id, messages: [
            Message(role: .user, text: "Tomatoes?"),
            Message(role: .assistant, text: "Plant them in spring.", modelID: Fixture.own.id)
        ])

        func makeTestSubject() async throws -> ChatPresenter {
            let server = server
            let chat = ChatDataProvider(
                fetchModels: { _ in [] },
                streamChat: { _, request in
                    let state = server.withLock { state in
                        state.askedModels.append(request.model.id)
                        return state
                    }
                    return AsyncThrowingStream { continuation in
                        if !state.isSilent, !state.isFailing {
                            continuation.yield(.text("An answer from \(request.model.displayName)."))
                        }
                        if let statistics = state.statistics {
                            continuation.yield(.statistics(statistics))
                        }
                        if !state.isHanging {
                            continuation.finish(throwing: state.isFailing ? PresenterFixtures.Unreachable() : nil)
                        }
                    }
                },
                complete: { _, _ in "" }
            )
            let settings = ServerSettings(ollamaAddress: "https://ollama.example", isFollowUpsEnabled: false)
            var dependencies = PresenterFixtures.chatDependencies()
            dependencies.chat = ChatInteractor(chat: chat, search: SearchDataProvider { _, _ in [] })
            dependencies.notifications = NotificationsFixture(permission: .denied).provider
            dependencies.settingsStore = PresenterFixtures.settingsStore(settings)
            dependencies.modelStore = ModelStore(fetchModels: { _ in [Fixture.own, Fixture.other] })
            dependencies.conversationStore = conversationStore
            dependencies.cloudUsageStore = CloudUsageStore(provider: usage.provider)
            let subject = ChatPresenter(dependencies: dependencies)
            await subject.refreshModelsAction()
            try await conversationStore.save(garden)
            subject.viewModel.conversation = garden
            subject.viewModel.selectedModel = Self.own
            return subject
        }
    }

    @Test func `asking another model adds a version written by it and leaves the chat's model as it was`() async throws {
        let fixture = Fixture()
        let subject = try await fixture.makeTestSubject()

        await subject.askAnotherModelAction(Fixture.other)

        let conversation = subject.viewModel.conversation
        let reply = try #require(conversation.messages.last)
        #expect(fixture.server.withLock { $0.askedModels } == [Fixture.other.id])
        #expect(conversation.messages.map(\.text) == ["Tomatoes?", "An answer from qwen3."])
        #expect(reply.allVersions.map(\.text) == ["Plant them in spring.", "An answer from qwen3."])
        #expect(reply.allVersions.map(\.modelID) == [Fixture.own.id, Fixture.other.id])
        #expect((reply.versionIndex, reply.modelID) == (1, Fixture.other.id))
        #expect(ReplyComparison.shownModelName(of: reply) == "qwen3")
        #expect(subject.viewModel.selectedModel == Fixture.own)
        #expect(conversation.modelID == Fixture.own.id)
        #expect(fixture.conversationStore.conversation(for: conversation.id)?.messages == conversation.messages)
        // The plan is asked about after a cloud model answered, though the chat's own model draws nothing from it.
        #expect(fixture.usage.askedCount == 1)
    }

    @Test func `trying again asks the chat's own model, and the next message is sent with it too`() async throws {
        let fixture = Fixture()
        let subject = try await fixture.makeTestSubject()
        await subject.askAnotherModelAction(Fixture.other)

        await subject.regenerateAction()
        await subject.submit(Message(role: .user, text: "And basil?"))

        #expect(fixture.server.withLock { $0.askedModels } == [Fixture.other.id, Fixture.own.id, Fixture.own.id])
        #expect(subject.viewModel.conversation.messages[1].allVersions.map(\.modelID) == [Fixture.own.id, Fixture.other.id, Fixture.own.id])
        #expect(subject.viewModel.conversation.messages.last?.modelID == Fixture.own.id)
        #expect(fixture.usage.askedCount == 1)
    }

    @Test(arguments: [true, false])
    func `another model that fails or says nothing leaves the reply as it was`(isFailing: Bool) async throws {
        let fixture = Fixture()
        let subject = try await fixture.makeTestSubject()
        fixture.server.withLock { state in
            state.isFailing = isFailing
            state.isSilent = !isFailing
        }

        await subject.askAnotherModelAction(Fixture.other)

        let reply = try #require(subject.viewModel.conversation.messages.last)
        #expect(subject.viewModel.conversation.messages.map(\.text) == ["Tomatoes?", "Plant them in spring."])
        #expect((reply.versionCount, reply.versionIndex, reply.modelID) == (1, 0, Fixture.own.id))
        #expect((subject.viewModel.error != nil) == isFailing)
        #expect(subject.viewModel.selectedModel == Fixture.own)
        #expect(fixture.conversationStore.conversation(for: fixture.garden.id)?.messages.map(\.text) == ["Tomatoes?", "Plant them in spring."])
    }

    @Test func `another model is offered for the last reply alone, and not while editing or making pictures`() async throws {
        let fixture = Fixture()
        let subject = try await fixture.makeTestSubject()
        await subject.submit(Message(role: .user, text: "And basil?"))
        let messages = subject.viewModel.conversation.messages

        #expect(messages.map { subject.canAskAnotherModel(for: $0) } == [false, false, false, true])

        subject.editAction(messages[0].id)
        #expect(!subject.canAskAnotherModel(for: messages[3]))
        subject.cancelEditAction()
        subject.viewModel.isPictureMode = true
        #expect(!subject.canAskAnotherModel(for: messages[3]))
        await subject.askAnotherModelAction(Fixture.other)
        #expect(subject.viewModel.conversation.messages == messages)
    }

    @Test func `another model is not offered for a report or a picture`() async throws {
        let subject = try await Fixture().makeTestSubject()
        let report = Message(role: .assistant, text: "A report.", isResearch: true)
        let picture = Message(role: .assistant, text: "", imagesJPEG: [Data([0xFF])])

        for reply in [report, picture] {
            subject.viewModel.conversation = subject.viewModel.conversation.updating(messages: [Message(role: .user, text: "Tomatoes?"), reply])
            #expect(!subject.canAskAnotherModel(for: reply))
        }
    }

    @Test func `nothing is asked of another model, or compared, while a reply is being written`() async throws {
        // Over a model whose first reply never finishes of its own accord.
        let subject = ChatTurnOrderTests.Fixture().makeTestSubject()
        subject.viewModel.selectedModel = ChatTurnOrderTests.Fixture.model
        let earlier = Message(role: .assistant, text: "b", otherVersions: [ReplyVersion(text: "a")], versionIndex: 1)
        subject.viewModel.conversation = Conversation(messages: [Message(role: .user, text: "Tomatoes?"), earlier])
        let written = Task { await subject.submit(Message(role: .user, text: "And mint?")) }
        for _ in 0..<400 where subject.viewModel.conversation.messages.last?.text != "Half a" {
            try? await Task.sleep(for: .milliseconds(10))
        }
        let writing = try #require(subject.viewModel.conversation.messages.last)

        await subject.askAnotherModelAction(Fixture.other)
        subject.compareAction(earlier.id)

        #expect(subject.viewModel.isStreaming)
        #expect(!subject.canAskAnotherModel(for: writing))
        #expect(!subject.canCompare(earlier))
        #expect(subject.viewModel.comparedMessageID == nil)
        #expect(subject.viewModel.conversation.messages.map(\.text) == ["Tomatoes?", "b", "And mint?", "Half a"])
        await subject.stopAction()
        await written.value
    }

    @Test func `using an answer from the comparison shows that version in the chat and closes the sheet`() async throws {
        let fixture = Fixture()
        let subject = try await fixture.makeTestSubject()
        await subject.askAnotherModelAction(Fixture.other)
        let reply = try #require(subject.viewModel.conversation.messages.last)

        subject.compareAction(reply.id)
        #expect(subject.viewModel.comparedMessageID == reply.id)
        #expect(subject.comparedMessage(reply.id) == reply)

        await subject.useComparedVersionAction(0)

        let chosen = try #require(subject.viewModel.conversation.messages.last)
        #expect(subject.viewModel.comparedMessageID == nil)
        #expect((chosen.text, chosen.versionIndex, chosen.modelID) == ("Plant them in spring.", 0, Fixture.own.id))
        #expect(chosen.allVersions == reply.allVersions)
        #expect(fixture.conversationStore.conversation(for: fixture.garden.id)?.messages.last == chosen)
    }

    @Test func `a reply with one version has nothing to compare`() async throws {
        let fixture = Fixture()
        let subject = try await fixture.makeTestSubject()

        subject.compareAction(fixture.garden.messages[1].id)

        #expect(!subject.canCompare(fixture.garden.messages[1]))
        #expect(subject.viewModel.comparedMessageID == nil)
    }
}
