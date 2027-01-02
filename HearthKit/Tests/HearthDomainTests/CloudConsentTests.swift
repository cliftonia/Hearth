import Foundation
import HearthData
@testable import HearthDomain
import Testing

/// Nothing goes to anyone but the user's own server until they have agreed to it.
struct CloudConsentTests {
    private static let onServer = ChatModel(id: ChatModel.ID("gemma4:latest"))
    private static let throughServer = ChatModel(id: ChatModel.ID("qwen3:cloud"), isCloud: true)
    private static let gemini = ChatModel(id: ModelAddress(provider: .gemini, name: "model-1").id)

    @Test(arguments: [(onServer, nil), (throughServer, .serverCloud), (gemini, .provider(.gemini))] as [(ChatModel, CloudRecipientKind?)])
    func `a model is read by its provider, by the server's cloud, or by nobody else`(model: ChatModel, recipient: CloudRecipientKind?) {
        #expect(CloudRecipientKind(of: model) == recipient)
    }

    @Test func `a request goes nowhere before its recipient is agreed to`() throws {
        let consent = CloudConsent.inMemory([.provider(.openAI)])
        let router = ChatRouter(
            server: CloudProviderDataProvider.inMemory().transport(.custom),
            cloud: CloudProviderDataProvider.inMemory().transport,
            endpoint: { _ in ChatEndpoint(baseURL: try #require(URL(string: "https://provider.example"))) },
            isAllowed: consent.isGiven
        )
        let server = URL(string: "https://ollama.example")

        #expect(throws: ChatError.consentNeeded) { try router.route(for: Self.gemini, serverURL: server) }
        #expect(throws: ChatError.consentNeeded) { try router.route(for: Self.throughServer, serverURL: server) }
        _ = try router.route(for: Self.onServer, serverURL: server)

        consent.give(.provider(.gemini))
        consent.give(.serverCloud)
        _ = try router.route(for: Self.gemini, serverURL: server)
        _ = try router.route(for: Self.throughServer, serverURL: server)
    }

    @Test func `consent is kept from one launch to the next, and can be taken back`() throws {
        let suite = "CloudConsentTests.\(UUID().uuidString)"
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let make = { @Sendable in UserDefaults(suiteName: suite) ?? .standard }

        CloudConsent.live(userDefaults: make).give(.provider(.gemini))
        CloudConsent.live(userDefaults: make).give(.serverCloud)
        let subject = CloudConsent.live(userDefaults: make)

        #expect(subject.isGiven(.provider(.gemini)) && subject.isGiven(.serverCloud) && !subject.isGiven(.provider(.openAI)))
        subject.withdraw(.provider(.gemini))
        #expect(!subject.isGiven(.provider(.gemini)) && subject.isGiven(.serverCloud))
        subject.withdrawAll()
        #expect(!subject.isGiven(.serverCloud))
    }

    @MainActor
    @Test func `removing a key, moving the custom provider and erasing everything each ask again`() throws {
        let base = CloudProviderDataProvider.inMemory()
        let consent = CloudConsent.inMemory()
        let store = CloudProviderStore(provider: CloudProviderDataProvider(
            keys: base.keys, loadCustom: base.loadCustom, saveCustom: base.saveCustom, transport: base.transport, consent: consent
        ))

        try store.removeKey(for: .gemini)
        #expect(store.consentNeeded(for: Self.gemini) == .provider(.gemini))
        store.allow(.provider(.gemini))
        #expect(store.consentNeeded(for: Self.gemini) == nil)

        try store.saveCustom(name: "Mine", address: "https://one.example/v1")
        store.allow(.provider(.custom))
        try store.saveCustom(name: "Renamed", address: "https://one.example/v1")
        #expect(consent.isGiven(.provider(.custom)))
        try store.saveCustom(name: "Renamed", address: "https://two.example/v1")
        #expect(!consent.isGiven(.provider(.custom)))

        try store.reset()
        #expect(store.consentNeeded(for: Self.gemini) == .provider(.gemini))
        #expect(store.consentNeeded(for: Self.throughServer) == .serverCloud)
    }
}
