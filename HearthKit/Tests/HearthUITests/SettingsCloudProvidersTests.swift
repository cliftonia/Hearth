import Foundation
import HearthDomain
@testable import HearthUI
import os
import Testing

/// The cloud providers' pages in the settings: saving, replacing and removing a key, testing it, the custom
/// provider's address, and what the chat makes of a provider's models.
@MainActor
struct SettingsCloudProvidersTests {
    /// A made-up key, long enough to stand for a real one.
    private static let secret = "sk-made-up-for-tests-0000wxyz"
    private static let other = "sk-made-up-for-tests-1111abcd"

    /// The settings over cloud providers whose keys are held in memory and whose answers the test sets.
    private struct Cloud {
        /// What a provider answers when asked for its models: their names, or a failure.
        let answer = OSAllocatedUnfairLock<Result<[String], ChatError>>(initialState: .success(["model-1", "model-2"]))
        let provider: CloudProviderDataProvider
        let store: CloudProviderStore
        let fixture: SettingsPresenterTests.Fixture

        @MainActor
        init(settings: ServerSettings = ServerSettings(ollamaAddress: "https://a.example")) {
            let answer = answer
            let transport = ChatTransport(
                fetchModels: { _ in try answer.withLock { $0 }.get().map { ChatModel(id: ChatModel.ID("openai::\($0)")) } },
                streamChat: { _, _ in AsyncThrowingStream { $0.finish() } },
                complete: { _, _ in "" }
            )
            provider = .inMemory(transport: transport)
            store = CloudProviderStore(provider: provider)
            fixture = SettingsPresenterTests.Fixture(settings: settings, cloud: store)
        }
    }

    @Test func `saving a key keeps it, empties the field, lists the provider's models and shows only the key's last characters`() async throws {
        let cloud = Cloud()
        let subject = cloud.fixture.makeTestSubject()
        subject.openCloudProviderAction(.openAI)
        #expect(subject.cloudProviderStatus(.openAI) == Strings.cloudProviderNoKey)
        #expect(subject.cloudProvidersStatus == Strings.cloudProvidersNone)

        subject.viewModel.providerKeyDraft = " \(Self.secret) "
        await subject.saveCloudProviderAction(.openAI)

        #expect(try cloud.provider.keys.read(.openAI)?.revealed == Self.secret)
        #expect(subject.viewModel.providerKeyDraft.isEmpty)
        #expect(subject.cloudProviderStatus(.openAI) == "Key saved ••••wxyz")
        #expect(subject.cloudProvidersStatus == Strings.cloudProvidersCount(number: 1))
        #expect(subject.viewModel.providerCheck == .succeeded(Strings.cloudProviderWorks(modelCount: 2)))
        #expect(cloud.fixture.announcements == [Strings.cloudProviderWorks(modelCount: 2)])
        #expect(cloud.store.models.count == 2)
        #expect(cloud.fixture.chatServerChangeCount == 1)
        #expect(!String(describing: subject.viewModel.providerCheck).contains(Self.secret))
    }

    @Test func `replacing a key keeps the new one in place of the old`() async throws {
        let cloud = Cloud()
        let subject = cloud.fixture.makeTestSubject()
        subject.viewModel.providerKeyDraft = Self.secret
        await subject.saveCloudProviderAction(.openAI)

        subject.viewModel.isReplacingProviderKey = true
        subject.viewModel.providerKeyDraft = Self.other
        await subject.saveCloudProviderAction(.openAI)

        #expect(try cloud.provider.keys.read(.openAI)?.revealed == Self.other)
        #expect(subject.cloudProviderStatus(.openAI) == "Key saved ••••abcd")
        #expect(!subject.viewModel.isReplacingProviderKey && subject.viewModel.providerKeyDraft.isEmpty)
        #expect(cloud.fixture.chatServerChangeCount == 2)
    }

    @Test func `removing a key forgets it and the provider's models`() async throws {
        let cloud = Cloud()
        let subject = cloud.fixture.makeTestSubject()
        subject.viewModel.providerKeyDraft = Self.secret
        await subject.saveCloudProviderAction(.openAI)

        subject.removeCloudKeyAction(.openAI)

        #expect(try cloud.provider.keys.read(.openAI) == nil)
        #expect(subject.cloudProviderStatus(.openAI) == Strings.cloudProviderNoKey)
        #expect(cloud.store.models.isEmpty)
        #expect(subject.viewModel.providerCheck == .idle)
        #expect(cloud.fixture.chatServerChangeCount == 2)
    }

    @Test func `a key with a space in it is not saved, and the page says why`() async throws {
        let cloud = Cloud()
        let subject = cloud.fixture.makeTestSubject()

        subject.viewModel.providerKeyDraft = "two words"
        await subject.saveCloudProviderAction(.openAI)

        #expect(try cloud.provider.keys.read(.openAI) == nil)
        #expect(subject.viewModel.providerCheck == .failed(Strings.cloudProviderInvalidKey))
        #expect(cloud.fixture.announcements == [Strings.cloudProviderInvalidKey])
        #expect(cloud.fixture.chatServerChangeCount == 0)
    }

    @Test func `a test that fails says why beneath the provider, and its row says so too`() async throws {
        let cloud = Cloud()
        let subject = cloud.fixture.makeTestSubject()
        subject.viewModel.providerKeyDraft = Self.secret
        await subject.saveCloudProviderAction(.openAI)

        cloud.answer.withLock { $0 = .failure(.cloud(.keyRejected)) }
        await subject.testCloudProviderAction(.openAI)
        #expect(subject.viewModel.providerCheck == .failed(Strings.cloudFailureKeyRejected))
        #expect(subject.cloudProviderFailure(.openAI) == Strings.cloudFailureKeyRejected)
        #expect(subject.cloudProviderStatus(.openAI) == Strings.cloudProviderKeyRejected)
        #expect(cloud.fixture.announcements.last == Strings.cloudFailureKeyRejected)

        cloud.answer.withLock { $0 = .failure(.cloud(.unreachable)) }
        await subject.testCloudProviderAction(.openAI)
        #expect(subject.cloudProviderStatus(.openAI) == Strings.cloudProviderUnreachable)
        #expect(subject.cloudProviderFailure(.openAI) == Strings.cloudFailureUnreachable)

        cloud.answer.withLock { $0 = .success(["model-1"]) }
        await subject.refreshCloudProvidersAction()
        #expect(subject.cloudProviderFailure(.openAI) == nil)
        #expect(subject.cloudProviderStatus(.openAI) == "Key saved ••••wxyz")
    }

    @Test(arguments: [
        (CloudFailureKind.keyRejected, false), (.limitReached, true), (.outOfCredit, true),
        (.modelNotFound, false), (.providerTrouble, true), (.notSetUp, false),
        (.addressRefused, false), (.unreachable, true), (.keyUnreadable, true)
    ])
    func `each failure of a provider has words of its own, and a retry only where one might help`(failure: CloudFailureKind, retries: Bool) {
        let configuration = ErrorViewConfiguration(from: ChatError.cloud(failure))

        #expect(configuration.message == failure.words && !configuration.message.isEmpty)
        #expect((configuration.retryActionLabel != nil) == retries)
    }

    @Test func `the custom provider is saved with its name and address, with a key only if one was typed`() async throws {
        let cloud = Cloud()
        let subject = cloud.fixture.makeTestSubject()
        subject.openCloudProviderAction(.custom)
        #expect(subject.cloudProviderStatus(.custom) == Strings.cloudProviderNotSetUp)
        #expect(subject.cloudProviderName(.custom) == Strings.cloudProviderCustom)

        subject.viewModel.customProviderName = "Mine"
        subject.viewModel.customProviderAddress = "http://api.example.com/v1"
        #expect(!subject.isCustomAddressPlain)
        await subject.saveCloudProviderAction(.custom)
        #expect(subject.viewModel.providerCheck == .failed(Strings.cloudFailureAddressRefused))
        #expect(cloud.store.custom == nil)

        subject.viewModel.customProviderAddress = "http://192.168.1.20:1234/v1"
        #expect(subject.isCustomAddressPlain)
        await subject.saveCloudProviderAction(.custom)
        #expect(cloud.store.custom == CustomProvider(name: "Mine", address: "http://192.168.1.20:1234/v1"))
        #expect(subject.cloudProviderName(.custom) == "Mine")
        #expect(subject.cloudProviderStatus(.custom) == Strings.cloudProviderKeyless)
        #expect(try cloud.provider.keys.read(.custom) == nil)

        subject.viewModel.providerKeyDraft = Self.secret
        await subject.saveCloudProviderAction(.custom)
        #expect(subject.cloudProviderStatus(.custom) == "Key saved ••••wxyz")

        subject.openCloudProviderAction(.custom)
        #expect(subject.viewModel.customProviderName == "Mine" && subject.viewModel.providerKeyDraft.isEmpty)
        subject.removeCustomProviderAction()
        #expect(cloud.store.custom == nil && subject.viewModel.customProviderAddress.isEmpty)
        #expect(try cloud.provider.keys.read(.custom) == nil)
    }

    @Test func `erasing everything forgets the cloud providers' keys`() async throws {
        let cloud = Cloud()
        let subject = cloud.fixture.makeTestSubject()
        subject.viewModel.providerKeyDraft = Self.secret
        await subject.saveCloudProviderAction(.openAI)
        subject.viewModel.customProviderName = "Mine"
        subject.viewModel.customProviderAddress = "https://example.com/v1"
        subject.viewModel.providerKeyDraft = Self.other
        await subject.saveCloudProviderAction(.custom)

        await subject.eraseAction()

        #expect(try CloudProviderKind.allCases.allSatisfy { try cloud.provider.keys.read($0) == nil })
        #expect(cloud.store.custom == nil && cloud.store.models.isEmpty)
        #expect(subject.cloudProvidersStatus == Strings.cloudProvidersNone)
    }

    @Test func `opening the settings asks the providers for their models afresh`() async throws {
        let cloud = Cloud()
        try cloud.store.saveKey(Self.secret, for: .openAI)
        let subject = cloud.fixture.makeTestSubject()

        await subject.loadAction()

        #expect(cloud.store.models.count == 2)
        #expect(subject.serversStatus == Strings.serversNotChecked)
    }

    // MARK: The chat

    @Test func `a provider's models are grouped under its name, the custom one under the user's name for it`() {
        #expect(ModelGroup.SourceKind.local.title(custom: nil) == Strings.localModels)
        #expect(ModelGroup.SourceKind.serverCloud.title(custom: nil) == Strings.cloudModels)
        #expect(ModelGroup.SourceKind.provider(.anthropic).title(custom: "Mine") == Strings.cloudProviderAnthropic)
        #expect(ModelGroup.SourceKind.provider(.custom).title(custom: "Mine") == "Mine")
        #expect(ModelGroup.SourceKind.provider(.custom).title(custom: "") == Strings.cloudProviderCustom)
    }

    @Test func `with a cloud provider and no chat server there is something to chat with, and side requests go to its model`() async throws {
        let cloud = Cloud(settings: ServerSettings())
        try cloud.store.saveKey(Self.secret, for: .openAI)
        var dependencies = PresenterFixtures.chatDependencies()
        dependencies.modelStore = ModelStore(fetchModels: { _ in [] }, cloud: cloud.store)
        let subject = ChatPresenter(dependencies: dependencies)
        #expect(subject.isServerConfigured)

        await subject.refreshModelsAction()

        let chosen = try #require(subject.viewModel.selectedModel)
        #expect(chosen.id.rawValue == "openai::model-1")
        #expect(subject.viewModel.error == nil)
        #expect(subject.modelGroups.map(\.source) == [.provider(.openAI)])
        #expect(subject.sideRequestModel(for: chosen) == chosen)
    }

    @Test func `a chat whose provider was removed falls back to a model there still is`() async throws {
        let cloud = Cloud()
        try cloud.store.saveKey(Self.secret, for: .openAI)
        var dependencies = PresenterFixtures.chatDependencies()
        dependencies.settingsStore = PresenterFixtures.settingsStore(ServerSettings(ollamaAddress: "https://a.example"))
        dependencies.modelStore = ModelStore(fetchModels: { _ in [ChatModel(id: ChatModel.ID("gemma4:latest"))] }, cloud: cloud.store)
        let subject = ChatPresenter(dependencies: dependencies)
        await subject.refreshModelsAction()
        let cloudModel = try #require(subject.models.first { !$0.isOnServer })
        subject.selectModelAction(cloudModel)
        #expect(subject.sideRequestModel(for: cloudModel)?.id.rawValue == "gemma4:latest")

        try cloud.store.removeKey(for: .openAI)
        await subject.refreshModelsAction()

        #expect(subject.viewModel.selectedModel?.id.rawValue == "gemma4:latest")
        #expect(subject.viewModel.error == nil)
    }
}
