import Foundation
import HearthCore
import HearthData
@testable import HearthDomain
import os
import Testing

/// How the cloud providers' keys are kept and forgotten, how their models are listed, and how the list of models
/// to chat with takes them in.
@MainActor
struct CloudProviderStoreTests {
    /// A store over keys held in memory, and a provider that lists what the test says.
    private final class Fixture: Sendable {
        let provider: CloudProviderDataProvider
        /// What the provider answers when asked for its models: a list, or a failure.
        let answer = OSAllocatedUnfairLock<Result<[String], ChatError>>(initialState: .success(["model-1", "model-2"]))
        let endpoints = Recorder<ChatEndpoint>()
        /// Let through one asking at a time when a test holds the provider back.
        let gate = OSAllocatedUnfairLock<CheckedContinuation<Void, Never>?>(initialState: nil)
        let isHeld = OSAllocatedUnfairLock(initialState: false)

        init(custom: CustomProvider? = nil) {
            let answer = answer
            let endpoints = endpoints
            let gate = gate
            let isHeld = isHeld
            let kept = OSAllocatedUnfairLock<CustomProvider?>(initialState: custom)
            provider = CloudProviderDataProvider(
                keys: .inMemory(),
                loadCustom: { kept.withLock { $0 } },
                saveCustom: { custom in kept.withLock { $0 = custom } },
                transport: { kind in
                    ChatTransport(
                        fetchModels: { endpoint in
                            endpoints.record(endpoint)
                            let models = try answer.withLock { $0 }.get().map { ChatModel(id: ModelAddress(provider: kind, name: $0).id) }
                            if isHeld.withLock({ $0 }) {
                                await withCheckedContinuation { continuation in gate.withLock { $0 = continuation } }
                            }
                            return models
                        },
                        streamChat: { _, _ in AsyncThrowingStream { $0.finish() } },
                        complete: { _, _ in "" }
                    )
                }
            )
        }
    }

    private static let secret = "sk-made-up-for-tests-0000wxyz"
    private static let other = "sk-made-up-for-tests-1111abcd"

    // MARK: The keys

    @Test func `keys held in memory are kept one to a provider, replaced and forgotten`() throws {
        let subject = CloudKeyVault.inMemory()

        try subject.write(.openAI, try #require(APIKey(Self.secret)))
        try subject.write(.anthropic, try #require(APIKey(Self.other)))
        try subject.write(.openAI, try #require(APIKey(Self.other + "2")))

        #expect(try subject.read(.openAI)?.revealed == Self.other + "2")
        #expect(try subject.read(.anthropic)?.revealed == Self.other)
        #expect(try subject.read(.gemini) == nil)
        try subject.remove(.openAI)
        try subject.remove(.gemini)
        #expect(try subject.read(.openAI) == nil)
        try subject.removeAll()
        #expect(try CloudProviderKind.allCases.allSatisfy { try subject.read($0) == nil })
    }

    @Test func `saving a key keeps it in the vault alone, and the store shows only its last characters`() throws {
        let fixture = Fixture()
        let subject = CloudProviderStore(provider: fixture.provider)
        #expect(!subject.isSetUp(.openAI) && subject.status(of: .openAI).keyHint == nil && !subject.hasProvider)

        try subject.saveKey("  \(Self.secret)\n", for: .openAI)

        #expect(try fixture.provider.keys.read(.openAI)?.revealed == Self.secret)
        #expect(subject.status(of: .openAI).keyHint == "wxyz")
        #expect(subject.isSetUp(.openAI) && subject.hasProvider)
        #expect(!subject.isSetUp(.anthropic))
        #expect(!String(describing: subject.statuses).contains(Self.secret))
        #expect(!String(reflecting: fixture.provider.keys).contains(Self.secret))
    }

    @Test func `a key that is empty or has a space in it is refused, and the saved one stays`() throws {
        let fixture = Fixture()
        let subject = CloudProviderStore(provider: fixture.provider)
        try subject.saveKey(Self.secret, for: .openAI)

        #expect(throws: CloudProviderError.invalidKey) { try subject.saveKey("   ", for: .openAI) }
        #expect(throws: CloudProviderError.invalidKey) { try subject.saveKey("two words", for: .openAI) }

        #expect(try fixture.provider.keys.read(.openAI)?.revealed == Self.secret)
    }

    @Test func `a store made later finds the keys already saved`() throws {
        let fixture = Fixture(custom: CustomProvider(name: "Mine", address: "https://example.com/v1"))
        try fixture.provider.keys.write(.gemini, try #require(APIKey(Self.secret)))

        let subject = CloudProviderStore(provider: fixture.provider)

        #expect(subject.status(of: .gemini).keyHint == "wxyz")
        #expect(subject.isSetUp(.custom) && subject.status(of: .custom).keyHint == nil)
        #expect(subject.custom?.name == "Mine")
    }

    // MARK: The models

    @Test func `the models are asked for with the saved key, and kept`() async throws {
        let fixture = Fixture()
        let subject = CloudProviderStore(provider: fixture.provider)
        try subject.saveKey(Self.secret, for: .openRouter)

        await subject.refresh()

        #expect(fixture.endpoints.values.map(\.baseURL) == [CloudProviderKind.openRouter.fixedURL])
        #expect(fixture.endpoints.values.first?.key?.revealed == Self.secret)
        #expect(subject.models.map(\.id.rawValue) == ["openrouter::model-1", "openrouter::model-2"])
        #expect(subject.status(of: .openRouter).hasAnswered && subject.status(of: .openRouter).failure == nil)
    }

    @Test func `a failure is kept for its provider, beside the models it listed before, and the others still list theirs`() async throws {
        let fixture = Fixture()
        let subject = CloudProviderStore(provider: fixture.provider)
        try subject.saveKey(Self.secret, for: .openAI)
        await subject.refresh()
        try subject.saveKey(Self.other, for: .anthropic)
        await subject.refresh(.anthropic)

        fixture.answer.withLock { $0 = .failure(.cloud(.keyRejected)) }
        await subject.refresh(.openAI)

        #expect(subject.status(of: .openAI).failure == .cloud(.keyRejected))
        #expect(subject.status(of: .openAI).models.count == 2)
        #expect(subject.status(of: .anthropic).failure == nil)
        #expect(subject.models.count == 4)
    }

    @Test func `only providers that have not answered are asked when the chat asks`() async throws {
        let fixture = Fixture()
        let subject = CloudProviderStore(provider: fixture.provider)
        try subject.saveKey(Self.secret, for: .openAI)
        await subject.refresh(onlyMissing: true)
        try subject.saveKey(Self.other, for: .gemini)

        await subject.refresh(onlyMissing: true)
        #expect(fixture.endpoints.values.map(\.baseURL) == [CloudProviderKind.openAI.fixedURL, CloudProviderKind.gemini.fixedURL])

        await subject.refresh()
        #expect(fixture.endpoints.values.count == 4)
    }

    @Test func `removing a key forgets it, the models with it, and an answer still on its way`() async throws {
        let fixture = Fixture()
        let subject = CloudProviderStore(provider: fixture.provider)
        try subject.saveKey(Self.secret, for: .openAI)
        await subject.refresh()
        fixture.isHeld.withLock { $0 = true }
        let asking = Task { await subject.refresh(.openAI) }
        while fixture.gate.withLock({ $0 }) == nil {
            await Task.yield()
        }

        try subject.removeKey(for: .openAI)
        fixture.gate.withLock { $0 }?.resume()
        await asking.value

        #expect(try fixture.provider.keys.read(.openAI) == nil)
        #expect(subject.status(of: .openAI) == CloudProviderStatus())
        #expect(subject.models.isEmpty && !subject.isSetUp(.openAI))
    }

    // MARK: The custom provider

    @Test func `the custom provider needs a name and an address a key may be sent to`() throws {
        let fixture = Fixture()
        let subject = CloudProviderStore(provider: fixture.provider)

        #expect(throws: CloudProviderError.missingName) { try subject.saveCustom(name: "  ", address: "https://example.com/v1") }
        #expect(throws: CloudProviderError.invalidAddress) { try subject.saveCustom(name: "Mine", address: "  ") }
        #expect(throws: CloudProviderError.addressRefused) { try subject.saveCustom(name: "Mine", address: "http://api.example.com/v1") }
        #expect(subject.custom == nil && fixture.provider.loadCustom() == nil)

        try subject.saveCustom(name: " Mine ", address: " http://192.168.1.20:1234/v1 ")

        #expect(subject.custom == CustomProvider(name: "Mine", address: "http://192.168.1.20:1234/v1"))
        #expect(fixture.provider.loadCustom() == subject.custom)
        #expect(subject.isSetUp(.custom))
        #expect(CloudProviderStore.isPlain(address: "http://192.168.1.20:1234/v1"))
        #expect(!CloudProviderStore.isPlain(address: "https://example.com/v1") && !CloudProviderStore.isPlain(address: "example.com/v1"))
        #expect(!CloudProviderStore.isPlain(address: "http://api.example.com/v1"))
    }

    @Test func `a key saved for one address is never kept for another`() throws {
        let fixture = Fixture()
        let subject = CloudProviderStore(provider: fixture.provider)
        try subject.saveCustom(name: "Mine", address: "https://example.com/v1")
        try subject.saveKey(Self.secret, for: .custom)

        try subject.saveCustom(name: "Renamed", address: "https://example.com/v2")
        #expect(try fixture.provider.keys.read(.custom)?.revealed == Self.secret)
        #expect(subject.status(of: .custom).keyHint == "wxyz")

        try subject.saveCustom(name: "Renamed", address: "https://elsewhere.example/v1")
        #expect(try fixture.provider.keys.read(.custom) == nil)
        #expect(subject.status(of: .custom).keyHint == nil)
    }

    @Test func `removing the custom provider forgets its name, its address and its key`() throws {
        let fixture = Fixture()
        let subject = CloudProviderStore(provider: fixture.provider)
        try subject.saveCustom(name: "Mine", address: "https://example.com/v1")
        try subject.saveKey(Self.secret, for: .custom)

        try subject.removeCustom()

        #expect(subject.custom == nil && fixture.provider.loadCustom() == nil)
        #expect(try fixture.provider.keys.read(.custom) == nil)
        #expect(!subject.isSetUp(.custom))
    }

    // MARK: Erasing, and the list of models

    @Test func `erasing everything forgets every key and the custom provider`() async throws {
        let fixture = Fixture()
        let subject = CloudProviderStore(provider: fixture.provider)
        try subject.saveCustom(name: "Mine", address: "https://example.com/v1")
        for kind in CloudProviderKind.allCases {
            try subject.saveKey(Self.secret + kind.rawValue, for: kind)
        }
        await subject.refresh()
        #expect(!subject.models.isEmpty)

        try subject.reset()

        #expect(try CloudProviderKind.allCases.allSatisfy { try fixture.provider.keys.read($0) == nil })
        #expect(fixture.provider.loadCustom() == nil && subject.custom == nil)
        #expect(subject.models.isEmpty && !subject.hasProvider)
        #expect(CloudProviderKind.allCases.allSatisfy { subject.status(of: $0) == CloudProviderStatus() })
    }

    @Test func `the cloud providers' models are listed after the server's, and without a server they are the list`() async throws {
        let fixture = Fixture()
        let cloud = CloudProviderStore(provider: fixture.provider)
        try cloud.saveKey(Self.secret, for: .anthropic)
        let subject = ModelStore(fetchModels: { _ in [ChatModel(id: ChatModel.ID("gemma4:latest"))] }, cloud: cloud)

        try await subject.refresh(settings: ServerSettings(ollamaAddress: "https://ollama.example"))
        #expect(subject.models.map(\.id.rawValue) == ["gemma4:latest", "anthropic::model-1", "anthropic::model-2"])
        #expect(subject.serverModels.count == 1 && subject.reachability == .reachable)
        #expect(subject.model(for: ChatModel.ID("anthropic::model-2")) != nil)

        await #expect(throws: ChatError.serverNotConfigured) { try await subject.refresh(settings: ServerSettings()) }
        #expect(subject.models.map(\.id.rawValue) == ["anthropic::model-1", "anthropic::model-2"])
        #expect(fixture.endpoints.values.count == 1)

        try cloud.removeKey(for: .anthropic)
        #expect(subject.models.isEmpty && subject.model(for: ChatModel.ID("anthropic::model-2")) == nil)
    }
}
