import Foundation
import HearthData
@testable import HearthDomain
import Testing

/// Which of OpenAI's and Gemini's models are taken to think, and the level each is told.
struct CloudEffortTests {
    private func thinks(_ name: String, _ provider: CloudProviderKind) -> Bool? {
        ChatModel(from: OpenAIModelDTO(id: name), provider: provider)?.canThink
    }

    private func request(_ name: String, _ provider: CloudProviderKind, _ level: ThinkingLevelKind, canThink: Bool = true) -> ChatRequest {
        let model = ChatModel(id: ModelAddress(provider: provider, name: name).id, canThink: canThink)
        return ChatRequest(model: model, messages: [PromptMessage(role: .user, text: "Hi")], thinking: level)
    }

    @Test(arguments: ["gpt-5.4-nano", "gpt-6.3-astra", "gpt-6.1-sol", "gpt-10", "o9-mini"])
    func `OpenAI's reasoning models offer a choice of effort`(name: String) {
        #expect(thinks(name, .openAI) == true)
    }

    @Test(arguments: ["gpt-4.1", "gpt-4o", "gpt-3.5-turbo", "gpt-5-chat-latest"])
    func `OpenAI's other models offer none`(name: String) {
        #expect(thinks(name, .openAI) == false)
    }

    @Test func `Gemini's thinking models offer a choice of effort, and no other provider's are guessed at`() {
        #expect(["models/gemini-2.5-pro", "models/gemini-4-neon", "models/gemini-flash-latest"].allSatisfy { thinks($0, .gemini) == true })
        #expect(["models/gemini-2.0-flash", "models/gemini-decision-1", "models/gemma-4"].allSatisfy { thinks($0, .gemini) == false })
        #expect(thinks("gpt-6", .custom) == false)
    }

    @Test(arguments: [
        ("gpt-5.4-nano", ["none", "low", "medium", "high"]), ("gpt-6.3-astra", ["low", "low", "medium", "high"]),
        ("gpt-5.4-pro", ["medium", "medium", "medium", "high"])
    ])
    func `OpenAI is told a level the model has, and the least of them for off where it cannot stop`(name: String, words: [String]) {
        let told = [ThinkingLevelKind.off, .low, .medium, .high].map { OpenAIResponsesRequestDTO(from: request(name, .openAI, $0)).reasoning?.effort }

        #expect(told == words)
        #expect(OpenAIResponsesRequestDTO(from: request(name, .openAI, .high, canThink: false)).reasoning == nil)
    }

    @Test(arguments: [("gemini-2.5-flash", "none"), ("gemini-2.5-pro", "low"), ("gemini-4-neon", "low")])
    func `Gemini is told in the field it reads, and for off as little as it allows`(name: String, off: String) throws {
        let body = OpenAIChatRequestDTO(from: request(name, .gemini, .off), provider: .gemini)
        let json = try #require(try JSONSerialization.jsonObject(with: try JSONEncoder().encode(body)) as? [String: Any])

        #expect(json["reasoning_effort"] as? String == off)
        #expect(json["reasoning"] == nil)
        #expect(OpenAIChatRequestDTO(from: request(name, .gemini, .high), provider: .gemini).reasoningEffort == "high")
        #expect(OpenAIChatRequestDTO(from: request(name, .custom, .high), provider: .custom).reasoningEffort == nil)
    }
}
