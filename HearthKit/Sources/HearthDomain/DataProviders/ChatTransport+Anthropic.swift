import Foundation
import HearthData
import os

/// What Anthropic's list of models says of one model, which decides how a request to it is written.
struct AnthropicModelTraits: Sendable, Equatable {
    enum ThinkingKind: Sendable, Equatable {
        case none
        /// The model decides how much to think; the request says how hard to try.
        case adaptive
        /// The request sets an allowance of tokens for thinking.
        case budget
    }

    var maxInputTokens: Int?
    var maxOutputTokens: Int?
    var thinking: ThinkingKind = .none
    /// The levels of effort the model accepts, by name.
    var efforts: Set<String> = []
}

public extension ChatTransport {
    /// Anthropic's Messages API.
    ///
    /// What a model can do is read from the list of models and kept, since a request must
    /// be written differently for models of different ages; a model not yet listed is sent a plain request. The
    /// token counts are the API's; the time is the app's own, from the request being sent to the reply ending.
    static func anthropic(service: AnthropicService = AnthropicService(), now: @escaping @Sendable () -> Date = { Date() }) -> ChatTransport {
        let traits = OSAllocatedUnfairLock<[ChatModel.ID: AnthropicModelTraits]>(initialState: [:])
        let stream: @Sendable (ChatEndpoint, ChatRequest) -> AsyncThrowingStream<ChatDelta, any Error> = { endpoint, request in
            let body = AnthropicMessagesRequestDTO(from: request, traits: traits.withLock { $0[request.model.id] })
            return reply(to: body, at: endpoint, service: service, now: now)
        }
        return ChatTransport(
            fetchModels: { endpoint in
                do {
                    let listed = try await service.fetchModels(endpoint: endpoint)
                    traits.withLock { traits in
                        for dto in listed {
                            traits[ChatModel(from: dto).id] = AnthropicModelTraits(from: dto)
                        }
                    }
                    return listed.map(ChatModel.init(from:)).sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
                } catch {
                    throw ChatError.cloudRemapping(error)
                }
            },
            streamChat: stream,
            complete: { endpoint, request in
                try await text(of: stream(endpoint, request))
            },
            contextLimit: { _, model in
                traits.withLock { $0[model.id]?.maxInputTokens }
            }
        )
    }
}

private extension ChatTransport {
    /// The reply to one request as it is written, ending with the API's token counts and the app's own time.
    static func reply(
        to body: AnthropicMessagesRequestDTO,
        at endpoint: ChatEndpoint,
        service: AnthropicService,
        now: @escaping @Sendable () -> Date
    ) -> AsyncThrowingStream<ChatDelta, any Error> {
        timedReply(now: now) { yield in
            var promptTokens: Int?
            var outputTokens: Int?
            var calls = ToolCallCollector()
            for try await event in service.streamMessages(endpoint: endpoint, request: body) {
                if let delta = ChatDelta(from: event) {
                    yield(delta)
                }
                if event.contentBlock?.type == "tool_use" {
                    calls.add(name: event.contentBlock?.name, arguments: nil)
                }
                calls.add(name: nil, arguments: event.delta?.partialJSON)
                promptTokens = event.message?.usage?.promptTokens ?? promptTokens
                outputTokens = event.usage?.outputTokens ?? event.message?.usage?.outputTokens ?? outputTokens
            }
            calls.deltas.forEach(yield)
            return promptTokens != nil || outputTokens != nil ? (prompt: promptTokens, output: outputTokens) : nil
        }
    }
}

// MARK: - Mapping to and from the API's types

extension AnthropicModelTraits {
    init(from dto: AnthropicModelDTO) {
        let thinks = dto.capabilities?.thinking
        var thinking = ThinkingKind.none
        if thinks?.supported == true {
            thinking = thinks?.types?.adaptive?.supported == true ? .adaptive : (thinks?.types?.enabled?.supported == true ? .budget : .none)
        }
        let effort = dto.capabilities?.effort
        let levels = [("low", effort?.low), ("medium", effort?.medium), ("high", effort?.high)]
        self.init(
            maxInputTokens: dto.maxInputTokens,
            maxOutputTokens: dto.maxTokens,
            thinking: thinking,
            efforts: effort?.supported == true ? Set(levels.filter { $0.1?.supported == true }.map(\.0)) : []
        )
    }
}

extension ChatModel {
    /// A model of which the list says nothing may be sent pictures, and nothing is claimed for it. Nor is it
    /// claimed to see when the list says what it can do and leaves pictures out.
    init(from dto: AnthropicModelDTO) {
        let id = ModelAddress(provider: .anthropic, name: dto.id).id
        let canThink = dto.capabilities?.thinking?.supported ?? false
        guard let canSee = dto.capabilities?.imageInput?.supported else {
            self = .undescribed(id: id, canThink: canThink, canUseTools: true)
            return
        }
        self.init(id: id, canThink: canThink, canSee: canSee, canUseTools: true)
    }
}

extension AnthropicMessagesRequestDTO {
    /// What a reply may run to when the list of models has not said, and the most that is ever asked for.
    static let fallbackMaxTokens = 8192
    static let largestMaxTokens = 32_000
    /// The least allowance for thinking the API accepts.
    static let smallestBudget = 1024

    /// The conversation as the API takes it: the instructions apart from the messages, and thinking asked for in
    /// the way the model accepts. With thinking off nothing is said of it, since the newest models refuse to be
    /// told not to think.
    init(from request: ChatRequest, traits: AnthropicModelTraits?) {
        let maxTokens = min(traits?.maxOutputTokens ?? Self.fallbackMaxTokens, Self.largestMaxTokens)
        let system = request.messages.filter { $0.role == .system && !$0.text.isEmpty }.map(\.text).joined(separator: "\n\n")
        let level = request.model.canThink && request.thinking != .off ? request.thinking : nil
        let kind = level == nil ? AnthropicModelTraits.ThinkingKind.none : (traits?.thinking ?? .none)
        var thinking: AnthropicThinkingDTO?
        var effort: String?
        switch kind {
        case .none:
            break
        case .adaptive:
            thinking = .adaptive
            effort = level.flatMap { traits?.efforts.contains($0.rawValue) == true ? $0.rawValue : nil }
        case .budget:
            let budget = min(Self.budget(for: level ?? .medium), maxTokens - Self.smallestBudget)
            thinking = budget >= Self.smallestBudget ? .enabled(budgetTokens: budget) : nil
        }
        self.init(
            model: ModelAddress(id: request.model.id).name,
            maxTokens: maxTokens,
            system: system.isEmpty ? nil : system,
            messages: request.messages.compactMap(AnthropicMessageDTO.init(from:)),
            thinking: thinking,
            effort: effort,
            tools: request.tools?.map(AnthropicToolDTO.init(from:))
        )
    }

    /// The allowance of tokens for thinking at each level, for a model that takes an allowance.
    private static func budget(for level: ThinkingLevelKind) -> Int {
        switch level {
        case .off:
            0
        case .low:
            2048
        case .medium:
            8192
        case .high:
            16_000
        }
    }
}

extension AnthropicMessageDTO {
    /// `nil` for the instructions, which are sent apart, and for a message with nothing in it, which the API
    /// refuses.
    init?(from message: PromptMessage) {
        guard message.role != .system, let message = message.forCloud else {
            return nil
        }
        let pictures = message.cloudImagesBase64.map(AnthropicContentBlockDTO.imageJPEG(base64:))
        self.init(role: message.role.rawValue, content: pictures + (message.text.isEmpty ? [] : [.text(message.text)]))
    }
}

extension ChatDelta {
    /// The words an event adds to the reply or to its thinking; `nil` for every other event.
    init?(from event: AnthropicStreamEventDTO) {
        guard event.type == "content_block_delta", let delta = event.delta else {
            return nil
        }
        if delta.type == "text_delta", let text = delta.text, !text.isEmpty {
            self = .text(text)
        } else if delta.type == "thinking_delta", let thinking = delta.thinking, !thinking.isEmpty {
            self = .thinking(thinking)
        } else {
            return nil
        }
    }
}
