import Foundation
import HearthCore
import HearthData
@testable import HearthDomain
import Testing

/// How a request finds the transport for its model, and what a turn with a cloud provider's model is sent.
struct ChatRouterTests {
    /// A router over transports that only say who they are and where they were sent.
    private struct Fixture {
        let calls = Recorder<String>()
        let endpoints = Recorder<ChatEndpoint>()
        let requests = Recorder<ChatRequest>()
        let cloud: CloudProviderDataProvider

        init(custom: CustomProvider? = nil, consent: CloudConsent = .inMemory()) {
            let calls = calls
            let endpoints = endpoints
            let requests = requests
            cloud = CloudProviderDataProvider(
                keys: .inMemory(),
                loadCustom: { custom },
                saveCustom: { _ in },
                transport: { provider in Self.transport(named: provider.rawValue, calls: calls, endpoints: endpoints, requests: requests) },
                consent: consent
            )
        }

        var router: ChatRouter {
            let cloud = cloud
            let server = Self.transport(named: "server", calls: calls, endpoints: endpoints, requests: requests)
            return ChatRouter(server: server, cloud: cloud.transport, endpoint: { try cloud.endpoint(for: $0) }, isAllowed: cloud.consent.isGiven)
        }

        private static func transport(
            named name: String,
            calls: Recorder<String>,
            endpoints: Recorder<ChatEndpoint>,
            requests: Recorder<ChatRequest>
        ) -> ChatTransport {
            ChatTransport(
                fetchModels: { _ in [] },
                streamChat: { endpoint, request in
                    calls.record(name)
                    endpoints.record(endpoint)
                    requests.record(request)
                    return AsyncThrowingStream { continuation in
                        continuation.yield(.text("Hello from \(name)"))
                        continuation.finish()
                    }
                },
                complete: { endpoint, _ in
                    calls.record(name)
                    endpoints.record(endpoint)
                    return "Title from \(name)"
                },
                contextLimit: { _, _ in name == "server" ? 8000 : 200_000 }
            )
        }
    }

    private static let serverURL = URL(string: "https://ollama.example")
    private static let secret = "sk-made-up-for-tests-0000wxyz"
    private static let local = ChatModel(id: ChatModel.ID("gemma4:latest"), canThink: true, canUseTools: true)

    private static func model(_ provider: CloudProviderKind) -> ChatModel {
        ChatModel(id: ModelAddress(provider: provider, name: "model-1").id)
    }

    private func texts(_ stream: AsyncThrowingStream<ChatDelta, any Error>) async throws -> [ChatDelta] {
        var deltas: [ChatDelta] = []
        for try await delta in stream {
            deltas.append(delta)
        }
        return deltas
    }

    @Test func `a server's model goes to the server, at the server's address and with no key`() async throws {
        let fixture = Fixture()
        let subject = ChatDataProvider.routed(by: fixture.router)

        let deltas = try await texts(subject.streamChat(Self.serverURL, ChatRequest(model: Self.local, messages: [])))

        #expect(deltas == [.text("Hello from server")])
        #expect(fixture.endpoints.values == [ChatEndpoint(baseURL: try #require(Self.serverURL))])
    }

    @Test(arguments: [CloudProviderKind.openAI, .gemini, .openRouter, .anthropic])
    func `a provider's model goes to that provider, at its own address and with its own key`(provider: CloudProviderKind) async throws {
        let fixture = Fixture()
        try fixture.cloud.keys.write(provider, try #require(APIKey(Self.secret + provider.rawValue)))
        let subject = ChatDataProvider.routed(by: fixture.router)

        let deltas = try await texts(subject.streamChat(Self.serverURL, ChatRequest(model: Self.model(provider), messages: [])))
        let title = try await subject.complete(nil, ChatRequest(model: Self.model(provider), messages: []))
        let limit = await subject.contextLimit(nil, Self.model(provider))

        #expect(deltas == [.text("Hello from \(provider.rawValue)")])
        #expect(title == "Title from \(provider.rawValue)")
        #expect(limit == 200_000)
        #expect(fixture.calls.values == [provider.rawValue, provider.rawValue])
        #expect(fixture.endpoints.values.allSatisfy { $0.baseURL == provider.fixedURL && $0.key?.revealed == Self.secret + provider.rawValue })
        #expect(provider.fixedURL?.scheme == "https")
    }

    @Test func `each provider is reached at its own host`() {
        #expect(CloudProviderKind.openAI.fixedURL?.absoluteString == "https://api.openai.com/v1")
        #expect(CloudProviderKind.gemini.fixedURL?.absoluteString == "https://generativelanguage.googleapis.com/v1beta/openai")
        #expect(CloudProviderKind.openRouter.fixedURL?.absoluteString == "https://openrouter.ai/api/v1")
        #expect(CloudProviderKind.anthropic.fixedURL?.absoluteString == "https://api.anthropic.com")
        #expect(CloudProviderKind.custom.fixedURL == nil)
    }

    @Test func `the custom provider is reached at the user's address, with or without a key`() async throws {
        let fixture = Fixture(custom: CustomProvider(name: "Mine", address: "http://192.168.1.20:1234/v1"))
        let subject = ChatDataProvider.routed(by: fixture.router)

        _ = try await texts(subject.streamChat(nil, ChatRequest(model: Self.model(.custom), messages: [])))
        try fixture.cloud.keys.write(.custom, try #require(APIKey(Self.secret)))
        _ = try await texts(subject.streamChat(nil, ChatRequest(model: Self.model(.custom), messages: [])))

        #expect(fixture.calls.values == ["custom", "custom"])
        #expect(fixture.endpoints.values.map(\.baseURL.absoluteString) == ["http://192.168.1.20:1234/v1", "http://192.168.1.20:1234/v1"])
        #expect(fixture.endpoints.values.map { $0.key?.revealed } == [nil, Self.secret])
    }

    @Test func `nothing is sent for a provider that is not set up, or to a plain address out on the internet`() async throws {
        let plain = Fixture(custom: CustomProvider(name: "Mine", address: "http://api.example.com/v1"))
        let missing = Fixture()
        try plain.cloud.keys.write(.custom, try #require(APIKey(Self.secret)))

        await #expect(throws: ChatError.cloud(.addressRefused)) {
            try await texts(ChatDataProvider.routed(by: plain.router).streamChat(nil, ChatRequest(model: Self.model(.custom), messages: [])))
        }
        await #expect(throws: ChatError.cloud(.notSetUp)) {
            try await texts(ChatDataProvider.routed(by: missing.router).streamChat(Self.serverURL, ChatRequest(model: Self.model(.openAI), messages: [])))
        }
        await #expect(throws: ChatError.cloud(.notSetUp)) {
            try await ChatDataProvider.routed(by: missing.router).complete(nil, ChatRequest(model: Self.model(.custom), messages: []))
        }
        #expect(plain.calls.values.isEmpty && missing.calls.values.isEmpty)
    }

    @Test func `a server's model without a server address, and a model of an unknown provider, go nowhere`() async {
        let fixture = Fixture()
        let subject = ChatDataProvider.routed(by: fixture.router)
        let unknown = ChatModel(id: ChatModel.ID("newprovider::model-1"))

        await #expect(throws: ChatError.serverNotConfigured) {
            try await texts(subject.streamChat(nil, ChatRequest(model: Self.local, messages: [])))
        }
        await #expect(throws: ChatError.noModelSelected) {
            try await texts(subject.streamChat(Self.serverURL, ChatRequest(model: unknown, messages: [])))
        }
        #expect(await subject.contextLimit(nil, Self.local) == nil)
        #expect(fixture.calls.values.isEmpty)
    }

    @Test func `a turn with a cloud model needs no chat server, is offered no tools, and still carries the user's instructions`() async throws {
        let fixture = Fixture()
        try fixture.cloud.keys.write(.anthropic, try #require(APIKey(Self.secret)))
        let chat = ChatDataProvider.routed(by: fixture.router)
        let subject = ChatInteractor(chat: chat, search: SearchDataProvider(fetchPage: { _ in "" }, search: { _, _ in [] }))
        let model = ChatModel(id: ModelAddress(provider: .anthropic, name: "model-x").id, canThink: true, canSee: true)
        let settings = ServerSettings(searchAddress: "https://search.example", customInstructions: "Use metric units.")
        let turn = ChatInteractor.Turn(
            history: [Message(role: .user, text: "How far is it?")],
            model: model,
            settings: settings,
            searchMode: .automatic,
            style: .chat,
            remember: { _ in .refused(.empty) }
        )

        let events = try await InteractorHarness.events(subject.run(turn))
        let title = try await subject.title(for: "How far is it?", model: model, settings: settings)

        let sent = try #require(fixture.requests.values.first)
        #expect(fixture.calls.values == ["anthropic", "anthropic"])
        #expect(events.contains(.text("Hello from anthropic")))
        #expect(!sent.isWebSearchOffered && !sent.isMemoryOffered)
        #expect(sent.messages.first?.role == .system && sent.messages.first?.text.contains("Use metric units.") == true)
        #expect(sent.messages.last == PromptMessage(role: .user, text: "How far is it?"))
        #expect(title == "Title from anthropic")
        await #expect(throws: ChatError.serverNotConfigured) {
            try await subject.title(for: "How far is it?", model: Self.local, settings: settings)
        }
    }
}
