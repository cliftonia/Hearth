import Foundation
import HearthDomain
@testable import HearthUI
import Testing

/// The user is asked before a chat first goes to anyone but their own server, and loses nothing by refusing.
@MainActor
struct ChatConsentTests {
    private nonisolated static let own = ChatModel(id: ChatModel.ID("gemma4:latest"))
    private nonisolated static let cloud = ChatModel(id: ChatModel.ID("qwen3:cloud"), isCloud: true)

    private func makeTestSubject(model: ChatModel) async -> ChatPresenter {
        let chat = ChatDataProvider(
            fetchModels: { _ in [] },
            streamChat: { _, _ in
                AsyncThrowingStream { continuation in
                    continuation.yield(.text("An answer."))
                    continuation.finish()
                }
            },
            complete: { _, _ in "" }
        )
        let base = CloudProviderDataProvider.inMemory()
        let providers = CloudProviderDataProvider(
            keys: base.keys, loadCustom: base.loadCustom, saveCustom: base.saveCustom, transport: base.transport, consent: .inMemory([])
        )
        var dependencies = PresenterFixtures.chatDependencies()
        dependencies.chat = ChatInteractor(chat: chat, search: SearchDataProvider { _, _ in [] })
        dependencies.settingsStore = PresenterFixtures.settingsStore(ServerSettings(ollamaAddress: "https://ollama.example", isFollowUpsEnabled: false))
        dependencies.modelStore = ModelStore(fetchModels: { _ in [Self.own, Self.cloud] }, cloud: CloudProviderStore(provider: providers))
        let subject = ChatPresenter(dependencies: dependencies)
        await subject.refreshModelsAction()
        subject.viewModel.selectedModel = model
        subject.viewModel.draft = "Hello"
        return subject
    }

    @Test func `a message to a cloud model waits for an answer, and goes once allowed`() async {
        let subject = await makeTestSubject(model: Self.cloud)

        await subject.sendAction()
        #expect(subject.viewModel.isAskingConsent)
        #expect(subject.viewModel.consentRecipient == .serverCloud)
        #expect(subject.viewModel.draft == "Hello" && subject.viewModel.conversation.messages.isEmpty)

        await subject.giveConsentAction()
        #expect(subject.viewModel.conversation.messages.map(\.text) == ["Hello", "An answer."])

        subject.viewModel.isAskingConsent = false
        subject.viewModel.draft = "Again"
        await subject.sendAction()
        #expect(!subject.viewModel.isAskingConsent && subject.viewModel.conversation.messages.count == 4)
    }

    @Test func `a voice conversation with a cloud model waits for an answer too`() async {
        let subject = await makeTestSubject(model: Self.cloud)
        let recorder = ChatScheduleTaskTests.Recorder()
        subject.delegate = recorder

        subject.voiceAction()
        #expect(subject.viewModel.isAskingConsent && recorder.voiceRequestCount == 0)

        await subject.giveConsentAction()
        #expect(recorder.voiceRequestCount == 1)
    }

    @Test func `what is shared into the message, or another chat, takes the question back`() async {
        let subject = await makeTestSubject(model: Self.cloud)

        await subject.sendAction()
        subject.receiveSharedAction(SharedContent(text: "Shared"))
        await subject.giveConsentAction()
        #expect(!subject.viewModel.isAskingConsent && subject.viewModel.draft == "Hello\nShared")

        await subject.sendAction()
        await subject.newChatAction()
        await subject.giveConsentAction()
        #expect(!subject.viewModel.isAskingConsent && subject.viewModel.conversation.messages.isEmpty)
    }

    @Test func `refusing keeps the message in the composer, and the next send asks again`() async {
        let subject = await makeTestSubject(model: Self.cloud)

        await subject.sendAction()
        subject.refuseConsentAction()
        subject.viewModel.isAskingConsent = false
        await subject.giveConsentAction()
        #expect(subject.viewModel.draft == "Hello" && subject.viewModel.conversation.messages.isEmpty)

        await subject.sendAction()
        #expect(subject.viewModel.isAskingConsent)
    }

    @Test func `a model on the user's own server is never asked about`() async {
        let subject = await makeTestSubject(model: Self.own)

        await subject.sendAction()

        #expect(!subject.viewModel.isAskingConsent && subject.viewModel.conversation.messages.count == 2)
    }

    @Test func `asking a cloud model for another version waits too, and keeps the first reply`() async {
        let subject = await makeTestSubject(model: Self.own)
        await subject.sendAction()

        await subject.askAnotherModelAction(Self.cloud)
        #expect(subject.viewModel.isAskingConsent && subject.viewModel.conversation.messages.last?.allVersions.count == 1)

        await subject.giveConsentAction()
        #expect(subject.viewModel.conversation.messages.last?.allVersions.count == 2)
    }
}
