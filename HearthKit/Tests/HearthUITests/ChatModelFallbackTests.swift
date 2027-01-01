import Foundation
import HearthDomain
@testable import HearthUI
import HearthWatchLink
import os
import Testing

/// Which model a chat is left with when the one it was held with is not listed, what models are called where two
/// would read alike, and how the watch says which one it chose.
@MainActor
struct ChatModelFallbackTests {
    /// A made-up key, long enough to stand for a real one.
    private static let secret = "sk-made-up-for-tests-0000wxyz"
    private static let local = ChatModel(id: ChatModel.ID("gemma4:latest"))

    /// A chat presenter over a chat server and cloud providers that each list one model, `gpt-x`.
    @MainActor
    private final class Fixture {
        /// Whether the chat server answers.
        let isServerUp = OSAllocatedUnfairLock(initialState: true)
        /// Whether the Keychain gives up the keys.
        let isLocked = OSAllocatedUnfairLock(initialState: false)
        /// Whether the cloud providers are kept from answering, as one that is slow or not to be reached.
        let isProviderHeld = OSAllocatedUnfairLock(initialState: false)
        let cloud: CloudProviderStore
        let localChat = Conversation(title: "Private", modelID: ChatModelFallbackTests.local.id, messages: [Message(role: .user, text: "A secret")])
        let cloudChat = Conversation(title: "Cloud", modelID: ChatModel.ID("openai::gpt-x"), messages: [Message(role: .user, text: "Hello")])
        /// A chat brought in from elsewhere, which has messages and was held with no model the app knows of.
        let importedChat = Conversation(title: "Imported", messages: [Message(role: .user, text: "Said elsewhere")])
        private let settings: ServerSettings

        init(settings: ServerSettings = ServerSettings(ollamaAddress: "https://a.example", defaultModelID: ChatModelFallbackTests.local.id)) {
            self.settings = settings
            let keys = CloudKeyVault.inMemory()
            let isLocked = isLocked
            let isProviderHeld = isProviderHeld
            let check: @Sendable () throws -> Void = {
                if isLocked.withLock({ $0 }) {
                    throw PresenterFixtures.Unreachable()
                }
            }
            let vault = CloudKeyVault(
                read: { kind in
                    try check()
                    return try keys.read(kind)
                },
                write: { try keys.write($0, $1) },
                remove: { try keys.remove($0) }
            )
            cloud = CloudProviderStore(provider: CloudProviderDataProvider(
                keys: vault,
                loadCustom: { nil },
                saveCustom: { _ in },
                transport: { kind in
                    ChatTransport(
                        fetchModels: { _ in
                            while isProviderHeld.withLock({ $0 }) {
                                try await Task.sleep(for: .milliseconds(2))
                            }
                            return [ChatModel(id: ModelAddress(provider: kind, name: "gpt-x").id)]
                        },
                        streamChat: { _, _ in AsyncThrowingStream { $0.finish() } },
                        complete: { _, _ in "" }
                    )
                }
            ))
        }

        func makeTestSubject() -> ChatPresenter {
            let isServerUp = isServerUp
            var dependencies = PresenterFixtures.chatDependencies()
            dependencies.settingsStore = PresenterFixtures.settingsStore(settings)
            dependencies.conversationStore = PresenterFixtures.conversationStore([localChat, cloudChat, importedChat])
            dependencies.modelStore = ModelStore(fetchModels: { _ in
                guard isServerUp.withLock({ $0 }) else {
                    throw PresenterFixtures.Unreachable()
                }
                return [ChatModelFallbackTests.local]
            }, cloud: cloud)
            return ChatPresenter(dependencies: dependencies)
        }
    }

    @Test func `with the server down a local chat is left with no model, never with a cloud provider's`() async throws {
        let fixture = Fixture()
        try fixture.cloud.saveKey(Self.secret, for: .openAI)
        fixture.isServerUp.withLock { $0 = false }
        let subject = fixture.makeTestSubject()

        await subject.loadAction()

        // The default is the server's model, which is not listed: the provider's model does not take its place.
        #expect(subject.models.map(\.id.rawValue) == ["openai::gpt-x"])
        #expect(subject.viewModel.selectedModel == nil)
        #expect(subject.viewModel.error != nil)

        // Nor does a cloud model chosen for another chat stay chosen when the local chat is opened.
        subject.selectModelAction(try #require(subject.models.first))
        await subject.selectConversationAction(fixture.localChat.id)
        #expect(subject.viewModel.selectedModel == nil)
        subject.viewModel.draft = "More of the secret"
        await subject.sendAction()
        #expect(subject.viewModel.conversation.messages.map(\.text) == ["A secret"])
        #expect(subject.viewModel.error?.message == ErrorViewConfiguration(from: ChatError.noModelSelected).message)

        // A new chat takes the default, which the user has since made the cloud model.
        await subject.newChatAction()
        #expect(subject.viewModel.selectedModel?.id.rawValue == "openai::gpt-x")
    }

    @Test func `a cloud chat whose provider was removed is not moved to another provider`() async throws {
        let fixture = Fixture(settings: ServerSettings())
        try fixture.cloud.saveKey(Self.secret, for: .openAI)
        try fixture.cloud.saveKey(Self.secret, for: .anthropic)
        let subject = fixture.makeTestSubject()
        await subject.loadAction()
        await subject.selectConversationAction(fixture.cloudChat.id)
        #expect(subject.viewModel.selectedModel?.id.rawValue == "openai::gpt-x")

        try fixture.cloud.removeKey(for: .openAI)
        await subject.refreshModelsAction()

        #expect(subject.models.map(\.id.rawValue) == ["anthropic::gpt-x"])
        #expect(subject.viewModel.selectedModel == nil)
    }

    @Test func `a key the Keychain gives up only later is read when the app comes to the front`() async throws {
        let fixture = Fixture(settings: ServerSettings())
        try fixture.cloud.saveKey(Self.secret, for: .openAI)
        fixture.isLocked.withLock { $0 = true }
        fixture.cloud.rereadKeys()
        let subject = fixture.makeTestSubject()
        await subject.loadAction()
        #expect(subject.models.isEmpty && subject.viewModel.selectedModel == nil)

        fixture.isLocked.withLock { $0 = false }
        await subject.rereadCloudKeysAction()

        #expect(subject.viewModel.selectedModel?.id.rawValue == "openai::gpt-x")
    }

    @Test func `a chat with messages and no model is not opened with a cloud provider's model chosen for another`() async throws {
        let fixture = Fixture()
        try fixture.cloud.saveKey(Self.secret, for: .openAI)
        let subject = fixture.makeTestSubject()
        await subject.loadAction()
        let provided = try #require(subject.models.first { $0.id.rawValue == "openai::gpt-x" })

        // The server's model, chosen on screen, stays: what was said goes nowhere new.
        await subject.selectConversationAction(fixture.importedChat.id)
        #expect(subject.viewModel.selectedModel == Self.local)

        // A provider's does not, even as the default: the chat was never held with it.
        await subject.newChatAction()
        subject.selectModelAction(provided)
        await subject.selectConversationAction(fixture.importedChat.id)
        #expect(subject.viewModel.selectedModel == Self.local)

        // With the server never reached there is no model for it, and fetching the models again changes nothing.
        let down = Fixture()
        try down.cloud.saveKey(Self.secret, for: .openAI)
        down.isServerUp.withLock { $0 = false }
        let unserved = down.makeTestSubject()
        await unserved.loadAction()
        unserved.selectModelAction(provided)
        await unserved.selectConversationAction(down.importedChat.id)
        #expect(unserved.viewModel.selectedModel == nil)
        await unserved.refreshModelsAction()
        #expect(unserved.viewModel.selectedModel == nil)
    }

    @Test(arguments: [(ChatModelFallbackTests.local.id, "gemma4:latest"), (ChatModel.ID("openai::gpt-x"), "openai::gpt-x")])
    func `the server's model is chosen while a provider has yet to answer, and gives way to the default once it has`(
        defaultID: ChatModel.ID,
        settled: String
    ) async throws {
        let fixture = Fixture(settings: ServerSettings(ollamaAddress: "https://a.example", defaultModelID: defaultID))
        try fixture.cloud.saveKey(Self.secret, for: .openAI)
        fixture.isProviderHeld.withLock { $0 = true }
        let subject = fixture.makeTestSubject()

        let loading = Task { await subject.loadAction() }
        for _ in 0..<2000 where subject.viewModel.selectedModel == nil {
            try await Task.sleep(for: .milliseconds(2))
        }

        #expect(subject.viewModel.selectedModel == Self.local)
        #expect(fixture.cloud.status(of: .openAI).isLoading)

        fixture.isProviderHeld.withLock { $0 = false }
        await loading.value
        #expect(subject.viewModel.selectedModel?.id.rawValue == settled)
    }

    // MARK: Names, and the watch

    @Test func `the watch is given a name for each model that no other has, and chooses by the model's identifier`() async throws {
        let fixture = Fixture()
        try fixture.cloud.saveKey(Self.secret, for: .openAI)
        try fixture.cloud.saveKey(Self.secret, for: .openRouter)
        let subject = fixture.makeTestSubject()
        await subject.loadAction()
        let openAI = "gpt-x · \(Strings.cloudProviderOpenAI)"
        let openRouter = "gpt-x · \(Strings.cloudProviderOpenRouter)"

        let status = AppCoordinator.watchStatus(conversations: [], chatPresenter: subject)

        #expect(status.modelNames == ["gemma4", openAI, openRouter])
        #expect(status.modelIDs == ["gemma4:latest", "openai::gpt-x", "openrouter::gpt-x"])
        #expect(status.modelName == "gemma4")
        let labels = subject.modelLabels
        let chosen = { (id: String?, name: String) in AppCoordinator.watchModel(id: id, name: name, among: subject.models, labels: labels)?.id.rawValue }
        // The identifier settles it, whatever the name says.
        #expect(chosen("openrouter::gpt-x", openAI) == "openrouter::gpt-x")
        // An older watch sends the name it was shown, and a name from before the names were told apart.
        #expect(chosen(nil, openRouter) == "openrouter::gpt-x")
        #expect(chosen(nil, "gemma4") == "gemma4:latest")
        #expect(chosen(nil, "gpt-x") == "openai::gpt-x")
        #expect(chosen("gone::model", "No such model") == nil)
    }

    @Test func `a status from a phone that sends no identifiers is still read, and a choice without one still sent`() throws {
        struct OldStatus: Codable {
            var sessions: [WatchSession] = []
            var modelNames = ["Large"]
            var modelName = "Large"
            var voiceName = ""
        }
        enum OldRequest: Codable, Equatable {
            case chooseModel(name: String)
        }

        let status = try WatchLinkCodec.decode(WatchStatus.self, from: WatchLinkCodec.encode(OldStatus()))
        let fromOldWatch = try WatchLinkCodec.decode(WatchRequest.self, from: WatchLinkCodec.encode(OldRequest.chooseModel(name: "Large")))
        let toOldPhone = try WatchLinkCodec.decode(OldRequest.self, from: WatchLinkCodec.encode(WatchRequest.chooseModel(name: "Large", id: "large:latest")))

        #expect(status.modelNames == ["Large"] && status.modelIDs.isEmpty)
        #expect(fromOldWatch == .chooseModel(name: "Large", id: nil))
        #expect(toOldPhone == .chooseModel(name: "Large"))
    }

    @Test func `nothing is claimed for a model of which only the name is known`() {
        let named = ChatModel.undescribed(id: ChatModel.ID("custom::text-model"))
        let seeing = ChatModel(id: ChatModel.ID("openrouter::vendor/seer"), canSee: true)

        #expect(ModelDropdown.detail(for: named).isEmpty)
        #expect(ModelDropdown.detail(for: seeing) == Strings.modelSees)
        #expect(named.canSee)
    }
}
