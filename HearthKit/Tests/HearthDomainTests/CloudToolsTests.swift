import Foundation
import HearthData
@testable import HearthDomain
import Testing

/// How a cloud provider's model is offered the app's tools, and how what it asks for is read.
struct CloudToolsTests {
    private func request(_ provider: CloudProviderKind, canUseTools: Bool = true, search: Bool = true, memory: Bool = true) -> ChatRequest {
        let model = ChatModel(id: ModelAddress(provider: provider, name: "model-1").id, canSee: true, canUseTools: canUseTools)
        let messages = [
            PromptMessage(role: .system, text: "Be brief."),
            PromptMessage(role: .user, text: "Remember this.", imagesJPEG: [Data("ABC".utf8)]),
            PromptMessage(role: .assistant, text: "", memoryRequest: .save("Likes tea")),
            PromptMessage(role: .tool, text: "Saved as m1.", memoryRequest: .save("Likes tea"))
        ]
        return ChatRequest(model: model, messages: messages, isWebSearchOffered: search, isMemoryOffered: memory)
    }

    @Test func `a model that can call tools is offered what the turn offers, by every provider's format`() {
        let names = ["web_search", "save_memory", "update_memory", "delete_memory"]

        #expect(OpenAIResponsesRequestDTO(from: request(.openAI)).tools?.map(\.name) == names)
        #expect(OpenAIChatRequestDTO(from: request(.gemini), provider: .gemini).tools?.map(\.function.name) == names)
        #expect(AnthropicMessagesRequestDTO(from: request(.anthropic), traits: nil).tools?.map(\.name) == names)
        #expect(OpenAIResponsesRequestDTO(from: request(.openAI, memory: false)).tools?.map(\.name) == ["web_search"])
    }

    @Test func `no tool is offered to a model that cannot call one, nor in a turn that offers none`() {
        #expect(OpenAIResponsesRequestDTO(from: request(.openAI, canUseTools: false)).tools == nil)
        #expect(OpenAIChatRequestDTO(from: request(.custom, canUseTools: false), provider: .custom).tools == nil)
        #expect(AnthropicMessagesRequestDTO(from: request(.anthropic, search: false, memory: false), traits: nil).tools == nil)
    }

    @Test func `OpenAI is given the chat in its roles, and a tool's result as words the user did not write`() {
        let body = OpenAIResponsesRequestDTO(from: request(.openAI))

        #expect(body.model == "model-1" && body.stream && !body.store)
        #expect(body.input == [
            OpenAIResponsesMessageDTO(role: "system", text: "Be brief."),
            OpenAIResponsesMessageDTO(role: "user", text: "Remember this.", imagesBase64: ["QUJD"]),
            OpenAIResponsesMessageDTO(role: "user", text: "This is the result of your save_memory call. The user did not write it.\n\nSaved as m1.")
        ])
    }

    @Test func `OpenAI's events give words, thinking and finished tool calls, and every other gives nothing`() {
        let event = { (type: String, delta: String?) in ChatDelta(from: OpenAIResponsesEventDTO(type: type, delta: delta)) }
        let call = { (name: String, arguments: String) in
            ChatDelta(from: OpenAIResponsesEventDTO(
                type: "response.output_item.done",
                item: OpenAIResponsesItemDTO(type: "function_call", name: name, arguments: arguments)
            ))
        }

        #expect(event("response.output_text.delta", "Hi") == .text("Hi"))
        #expect(event("response.refusal.delta", "No") == .text("No"))
        #expect(event("response.reasoning_summary_text.delta", "Hm") == .thinking("Hm"))
        #expect(event("response.output_text.delta", "") == nil)
        #expect(event("response.function_call_arguments.delta", "{") == nil)
        #expect(call("web_search", #"{"query":"tides","category":"news"}"#) == .searchRequested(SearchRequest(query: "tides", kind: .news)))
        #expect(call("delete_memory", #"{"id":"m3"}"#) == .memoryRequested(.delete(Memory.ID("m3"))))
        #expect(call("launch_rocket", "{}") == nil)
        #expect(ChatDelta(from: OpenAIResponsesEventDTO(type: "response.output_item.done", item: OpenAIResponsesItemDTO(type: "message"))) == nil)
    }

    @Test func `tool calls are put together from their pieces, and one cut short asks for nothing`() {
        var calls = ToolCallCollector()
        calls.add(name: nil, arguments: "stray")
        calls.add(name: "web_search", arguments: "")
        calls.add(name: nil, arguments: #"{"query":"#)
        calls.add(name: "", arguments: #""tides"}"#)
        calls.add(name: "save_memory", arguments: #"{"text":"Likes tea"}"#)
        calls.add(name: "web_search", arguments: #"{"query":"cut"#)

        #expect(calls.deltas == [.searchRequested(SearchRequest(query: "tides")), .memoryRequested(.save("Likes tea"))])
    }

    @Test func `tools are claimed only for models known to call them`() {
        let canCall = { (name: String, provider: CloudProviderKind) in ChatModel(from: OpenAIModelDTO(id: name), provider: provider)?.canUseTools }

        #expect(canCall("gpt-x", .openAI) == true)
        #expect(canCall("chatgpt-x-latest", .openAI) == false)
        #expect(canCall("models/gemini-x", .gemini) == true)
        #expect(canCall("models/gemma-x", .gemini) == false)
        #expect(canCall("vendor/silent", .openRouter) == false)
        #expect(canCall("llama", .custom) == false)
        #expect(ChatModel(from: AnthropicModelDTO(id: "model-x")).canUseTools)
    }
}
