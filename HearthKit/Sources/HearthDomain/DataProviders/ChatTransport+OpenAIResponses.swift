import Foundation
import HearthData

// OpenAI's own models are asked through its Responses API, where all of them call tools. The services that borrowed
// its older chat format are asked in that (`ChatTransport+OpenAI.swift`).

extension ChatTransport {
    /// OpenAI's reply to one request as it is written.
    static func openAIReply(
        to request: ChatRequest,
        at endpoint: ChatEndpoint,
        service: OpenAIChatService,
        now: @escaping @Sendable () -> Date
    ) -> AsyncThrowingStream<ChatDelta, any Error> {
        let body = OpenAIResponsesRequestDTO(from: request)
        return timedReply(now: now) { yield in
            var usage: OpenAIResponsesUsageDTO?
            for try await event in service.streamResponse(endpoint: endpoint, request: body) {
                if let delta = ChatDelta(from: event) {
                    yield(delta)
                }
                usage = event.response?.usage ?? usage
            }
            return usage.map { (prompt: $0.inputTokens, output: $0.outputTokens) }
        }
    }
}

extension OpenAIResponsesRequestDTO {
    init(from request: ChatRequest) {
        let name = ModelAddress(id: request.model.id).name
        let effort = request.model.canThink ? CloudEffort.word(for: request.thinking, model: name, provider: .openAI) : nil
        self.init(
            model: name,
            input: request.messages.compactMap(\.forCloud).map { message in
                OpenAIResponsesMessageDTO(role: message.role.rawValue, text: message.text, imagesBase64: message.cloudImagesBase64)
            },
            tools: request.tools?.map(OpenAIResponsesToolDTO.init(from:)),
            reasoning: effort.map(OpenAIReasoningDTO.init(effort:))
        )
    }
}

extension ChatDelta {
    /// What an event adds to the reply; `nil` for an event that adds nothing the app shows or does.
    init?(from event: OpenAIResponsesEventDTO) {
        let words = event.delta.flatMap { $0.isEmpty ? nil : $0 }
        if let words, ["response.output_text.delta", "response.refusal.delta"].contains(event.type) {
            self = .text(words)
        } else if let words, ["response.reasoning_summary_text.delta", "response.reasoning_text.delta"].contains(event.type) {
            self = .thinking(words)
        } else if event.type == "response.output_item.done", let item = event.item, item.type == "function_call" {
            var calls = ToolCallCollector()
            calls.add(name: item.name, arguments: item.arguments)
            guard let asked = calls.deltas.first else {
                return nil
            }
            self = asked
        } else {
            return nil
        }
    }
}
