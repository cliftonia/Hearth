import Foundation
@testable import HearthDomain
import Testing

/// Which model a chat is held with when the one it wants is not listed, and what models are called where two
/// would read alike.
struct ModelFallbackRuleTests {
    private static let local = ChatModel(id: ChatModel.ID("gemma4:latest"))
    private static let other = ChatModel(id: ChatModel.ID("qwen4:latest"))
    private static let openAI = ChatModel(id: ModelAddress(provider: .openAI, name: "gpt-x").id)
    private static let anthropic = ChatModel(id: ModelAddress(provider: .anthropic, name: "model-x").id)

    private func offer(server: [ChatModel] = [], cloud: [ChatModel] = [], isServerConfigured: Bool = true) -> ModelFallbackRule.Offer {
        ModelFallbackRule.Offer(serverModels: server, cloudModels: cloud, isServerConfigured: isServerConfigured)
    }

    @Test func `a chat whose server model is not listed is never moved to a cloud provider`() {
        // The server is down and one cloud key is saved: the provider's models are all there is.
        let down = offer(cloud: [Self.openAI])

        #expect(ModelFallbackRule.model(chatID: Self.local.id, defaultID: Self.local.id, offer: down) == nil)
        #expect(ModelFallbackRule.model(chatID: nil, defaultID: Self.local.id, offer: down) == nil)
        #expect(ModelFallbackRule.model(chatID: Self.local.id, defaultID: Self.openAI.id, offer: down) == nil)
        #expect(ModelFallbackRule.model(chatID: Self.local.id, defaultID: nil, current: Self.openAI, offer: down) == nil)
    }

    @Test func `a chat whose provider was removed goes to the server's model, never to another provider's`() {
        let others = offer(server: [Self.other, Self.local], cloud: [Self.anthropic])

        #expect(ModelFallbackRule.model(chatID: Self.openAI.id, defaultID: nil, offer: others) == Self.other)
        #expect(ModelFallbackRule.model(chatID: Self.openAI.id, defaultID: Self.local.id, offer: others) == Self.local)
        #expect(ModelFallbackRule.model(chatID: Self.openAI.id, defaultID: Self.anthropic.id, current: Self.anthropic, offer: others) == Self.other)
        #expect(ModelFallbackRule.model(chatID: Self.openAI.id, defaultID: nil, offer: offer(cloud: [Self.anthropic], isServerConfigured: false)) == nil)
        #expect(ModelFallbackRule.model(chatID: ChatModel.ID("newprovider::m"), defaultID: nil, offer: offer(cloud: [Self.anthropic])) == nil)
    }

    @Test func `the model that is wanted is chosen wherever it is, the chat's before the default`() {
        let all = offer(server: [Self.local, Self.other], cloud: [Self.openAI])

        #expect(ModelFallbackRule.model(chatID: Self.openAI.id, defaultID: Self.local.id, offer: all) == Self.openAI)
        #expect(ModelFallbackRule.model(chatID: nil, defaultID: Self.openAI.id, offer: all) == Self.openAI)
        #expect(ModelFallbackRule.model(chatID: Self.other.id, defaultID: Self.openAI.id, offer: all) == Self.other)
        // A server model that is gone gives way to the server model chosen at this moment, then to the default.
        let gone = ChatModel.ID("removed:latest")
        #expect(ModelFallbackRule.model(chatID: gone, defaultID: Self.local.id, current: Self.other, offer: all) == Self.other)
        #expect(ModelFallbackRule.model(chatID: gone, defaultID: Self.other.id, current: Self.openAI, offer: all) == Self.other)
    }

    @Test func `with no model ever chosen the server's first is taken, and a provider's only when there is no server`() {
        #expect(ModelFallbackRule.model(chatID: nil, defaultID: nil, offer: offer(server: [Self.local], cloud: [Self.openAI])) == Self.local)
        #expect(ModelFallbackRule.model(chatID: nil, defaultID: nil, offer: offer(cloud: [Self.openAI])) == nil)
        #expect(ModelFallbackRule.model(chatID: nil, defaultID: nil, offer: offer(cloud: [Self.openAI], isServerConfigured: false)) == Self.openAI)
        #expect(ModelFallbackRule.model(chatID: nil, defaultID: nil, offer: offer(isServerConfigured: false)) == nil)
    }

    // MARK: Names

    @Test func `models that share a short name are told apart by where they are found`() {
        let router = ChatModel(id: ModelAddress(provider: .openRouter, name: "openai/gpt-x").id)
        let passedOn = ChatModel(id: ChatModel.ID("gemma4:cloud"), isCloud: true)

        let names = ModelNamer.names(for: [Self.local, passedOn, Self.openAI, router, Self.anthropic])

        #expect(names[Self.local.id] == ModelName(name: "gemma4", source: .local))
        #expect(names[passedOn.id] == ModelName(name: "gemma4", source: .serverCloud))
        #expect(names[Self.openAI.id] == ModelName(name: "gpt-x", source: .provider(.openAI)))
        #expect(names[router.id] == ModelName(name: "gpt-x", source: .provider(.openRouter)))
        #expect(names[Self.anthropic.id] == ModelName(name: "model-x"))
    }

    @Test func `two models of one source whose names end alike go by the whole of their names`() {
        let first = ChatModel(id: ModelAddress(provider: .openRouter, name: "vendor-a/model").id)
        let second = ChatModel(id: ModelAddress(provider: .openRouter, name: "vendor-b/model").id)

        let names = ModelNamer.names(for: [first, second])

        #expect(names[first.id] == ModelName(name: "vendor-a/model"))
        #expect(names[second.id] == ModelName(name: "vendor-b/model"))
    }

    @Test func `a chat with messages and no model is given only a model on the user's own server`() {
        let all = offer(server: [Self.local, Self.other], cloud: [Self.openAI])
        let model = { (defaultID: ChatModel.ID?, current: ChatModel?, offer: ModelFallbackRule.Offer) in
            ModelFallbackRule.model(chatID: nil, defaultID: defaultID, current: current, hasMessages: true, offer: offer)
        }

        // The model on screen stays only if it is the server's; a provider's gives way to the default, if that is the server's.
        #expect(model(Self.local.id, Self.other, all) == Self.other)
        #expect(model(Self.other.id, Self.openAI, all) == Self.other)
        #expect(model(Self.openAI.id, Self.openAI, all) == Self.local)
        #expect(model(Self.openAI.id, nil, offer(cloud: [Self.openAI])) == nil)
        #expect(model(nil, Self.openAI, offer(cloud: [Self.openAI], isServerConfigured: false)) == nil)
    }
}
