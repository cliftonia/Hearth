import Foundation
@testable import HearthDomain
import Testing

/// How a model's identifier says where the model is found, how models are grouped for a picker, and which model
/// the short requests beside a chat go to.
struct CloudModelTests {
    private static let local = ChatModel(id: ChatModel.ID("gemma4:latest"))
    private static let passedOn = ChatModel(id: ChatModel.ID("glm-5.3:cloud"), isCloud: true)
    private static let openAI = ChatModel(id: ModelAddress(provider: .openAI, name: "gpt-x").id)
    private static let custom = ChatModel(id: ModelAddress(provider: .custom, name: "llama3:8b").id)

    @Test(arguments: CloudProviderKind.allCases)
    func `a provider's model keeps its provider and its name through its identifier`(provider: CloudProviderKind) {
        let names = ["gpt-x", "vendor/model:free", "llama3:8b", "models/with::colons", "a b"]
        for name in names {
            let address = ModelAddress(provider: provider, name: name)

            let read = ModelAddress(id: address.id)

            #expect(read == address)
            #expect(read.provider == provider)
            #expect(address.id.rawValue == "\(provider.rawValue)::\(name)")
        }
    }

    @Test(arguments: ["gemma4:latest", "hf.co/someone/model:Q4", "registry.example:5000/library/model:tag", "::odd", "odd::", "Not A Provider::x", "a1::x"])
    func `a server's model is the server's, whatever its name looks like`(name: String) {
        let address = ModelAddress(id: ChatModel.ID(name))

        #expect(address.source == .server)
        #expect(address.name == name)
        #expect(address.id.rawValue == name)
        #expect(ChatModel(id: ChatModel.ID(name)).isOnServer)
    }

    @Test func `a model of a provider this app does not know is told apart, and kept as it was written`() {
        let address = ModelAddress(id: ChatModel.ID("newprovider::model-1"))

        #expect(address.source == .unknownProvider("newprovider"))
        #expect(address.provider == nil)
        #expect(address.id.rawValue == "newprovider::model-1")
        #expect(!ChatModel(id: address.id).isOnServer)
    }

    @Test func `a model is shown by its name alone, without its provider`() {
        #expect(Self.openAI.displayName == "gpt-x")
        #expect(ChatModel(id: ModelAddress(provider: .openRouter, name: "vendor/model-2").id).displayName == "model-2")
        #expect(Self.custom.displayName == "llama3:8b")
        #expect(Self.local.displayName == "gemma4")
    }

    @Test func `models are grouped by where they are found, the server's first, and a source with none has no group`() {
        let anthropic = ChatModel(id: ModelAddress(provider: .anthropic, name: "model-x").id)

        let groups = ModelGrouper.groups(of: [Self.custom, anthropic, Self.passedOn, Self.openAI, Self.local])

        #expect(groups.map(\.source) == [.local, .serverCloud, .provider(.openAI), .provider(.anthropic), .provider(.custom)])
        #expect(groups.map(\.models) == [[Self.local], [Self.passedOn], [Self.openAI], [anthropic], [Self.custom]])
        #expect(ModelGrouper.groups(of: [Self.openAI]).map(\.source) == [.provider(.openAI)])
        #expect(ModelGrouper.groups(of: []).isEmpty)
    }

    @Test func `side requests stay with a server model, and with a cloud model only when there is no server`() {
        let server = [Self.passedOn, Self.local]

        #expect(SideRequestRule.model(for: Self.local, isServerConfigured: true, serverModels: server, defaultID: nil) == Self.local)
        #expect(SideRequestRule.model(for: Self.openAI, isServerConfigured: false, serverModels: [], defaultID: nil) == Self.openAI)
        #expect(SideRequestRule.model(for: Self.openAI, isServerConfigured: true, serverModels: server, defaultID: nil) == Self.local)
        // A model the server runs itself comes before one it passes on, even when the latter is the default.
        #expect(SideRequestRule.model(for: Self.openAI, isServerConfigured: true, serverModels: server, defaultID: Self.passedOn.id) == Self.local)
        let passedOnOnly = [ChatModel(id: ChatModel.ID("kimi:cloud"), isCloud: true), Self.passedOn]
        #expect(SideRequestRule.model(for: Self.openAI, isServerConfigured: true, serverModels: passedOnOnly, defaultID: Self.passedOn.id) == Self.passedOn)
        #expect(SideRequestRule.model(for: Self.openAI, isServerConfigured: true, serverModels: server, defaultID: Self.openAI.id) == Self.local)
        #expect(SideRequestRule.model(for: Self.openAI, isServerConfigured: true, serverModels: [Self.passedOn], defaultID: nil) == Self.passedOn)
    }

    @Test func `a side request for a cloud chat is not made when the server has no model for it`() {
        #expect(SideRequestRule.model(for: Self.openAI, isServerConfigured: true, serverModels: [], defaultID: nil) == nil)
    }

    @Test func `the hub is offered no cloud provider's model for a task`() {
        let lookalike = ChatModel(id: ModelAddress(provider: .custom, name: "glm-5.3:cloud").id)

        #expect(ScheduledTask.cloudModels(from: [Self.local, Self.passedOn, Self.openAI, Self.custom, lookalike]) == [Self.passedOn])
    }
}
