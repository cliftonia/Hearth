import Foundation
import HearthData
import os

public extension ChatTransport {
    /// A service that speaks the OpenAI chat format: OpenAI, Gemini through its compatible address, OpenRouter, or
    /// one the user runs. `provider` says which, for the few things they do differently.
    ///
    /// OpenAI itself is asked through its newer Responses API, the others through chat completions. Ollama's own
    /// options are not sent. The token counts are the service's; the time
    /// is the app's own, from the request being sent to the reply ending, since the format gives none.
    static func openAICompatible(
        _ provider: CloudProviderKind,
        service: OpenAIChatService = OpenAIChatService(),
        now: @escaping @Sendable () -> Date = { Date() }
    ) -> ChatTransport {
        let traits = OSAllocatedUnfairLock<[ChatModel.ID: OpenAIModelTraits]>(initialState: [:])
        let stream: @Sendable (ChatEndpoint, ChatRequest) -> AsyncThrowingStream<ChatDelta, any Error> = { endpoint, request in
            if provider == .openAI {
                return openAIReply(to: request, at: endpoint, service: service, now: now)
            }
            let mustThink = traits.withLock { $0[request.model.id]?.mustThink } ?? false
            let body = OpenAIChatRequestDTO(from: request, provider: provider, mustThink: mustThink)
            return timedReply(now: now) { yield in
                var usage: OpenAIUsageDTO?
                var calls = ToolCallCollector()
                for try await chunk in service.streamChat(endpoint: endpoint, request: body) {
                    ChatDelta.deltas(from: chunk).forEach(yield)
                    chunk.choices?.first?.delta?.toolCalls.forEach { calls.add(name: $0.function?.name, arguments: $0.function?.arguments) }
                    usage = chunk.usage ?? usage
                }
                calls.deltas.forEach(yield)
                return usage.map { (prompt: $0.promptTokens, output: $0.completionTokens) }
            }
        }
        return ChatTransport(
            fetchModels: { endpoint in
                do {
                    let listed = OpenAIModelDTO.withoutSnapshots(try await service.fetchModels(endpoint: endpoint))
                    let known = listed.compactMap { dto in (ChatModel(from: dto, provider: provider)).map { ($0, OpenAIModelTraits(from: dto)) } }
                    traits.withLock { traits in
                        for (model, said) in known {
                            traits[model.id] = said
                        }
                    }
                    return known.map(\.0).sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
                } catch {
                    throw ChatError.cloudRemapping(error)
                }
            },
            streamChat: stream,
            complete: { endpoint, request in
                try await text(of: stream(endpoint, request))
            },
            contextLimit: { _, model in
                traits.withLock { $0[model.id]?.contextLength }
            }
        )
    }
}

/// What a service's list of models says of one model, kept for writing requests to it.
struct OpenAIModelTraits: Sendable, Equatable {
    var contextLength: Int?
    /// Whether the model always thinks, and refuses a request that tells it not to.
    var mustThink = false

    init(from dto: OpenAIModelDTO) {
        contextLength = dto.contextLength
        mustThink = dto.reasoning?.mandatory == true
    }
}

extension OpenAIModelDTO {
    /// The list without a model's dated copies, such as `gpt-x-2026-03-05`, where the model itself is listed: the
    /// name without a date is the newest of them.
    static func withoutSnapshots(_ listed: [OpenAIModelDTO]) -> [OpenAIModelDTO] {
        let names = Set(listed.map(\.id))
        return listed.filter { model in
            guard let date = model.id.range(of: #"-\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) else {
                return true
            }
            return !names.contains(String(model.id[..<date.lowerBound]))
        }
    }
}

// MARK: - Mapping to and from the service's types

extension OpenAIChatRequestDTO {
    /// The conversation as the service takes it. OpenRouter and Gemini are told how hard to think, each in its own
    /// field, and only for a model that can. Of a custom provider nothing is known, and it is told nothing.
    ///
    /// - Parameter mustThink: Whether the model refuses to be told not to think. With thinking off, such a model is
    ///   told nothing of thinking and thinks as it will.
    init(from request: ChatRequest, provider: CloudProviderKind, mustThink: Bool = false) {
        let thinks = provider == .openRouter && request.model.canThink && !(mustThink && request.thinking == .off)
        let name = ModelAddress(id: request.model.id).name
        self.init(
            model: name,
            messages: request.messages.compactMap(OpenAIMessageDTO.init(from:)),
            reasoning: thinks ? OpenAIReasoningDTO(effort: request.thinking == .off ? "none" : request.thinking.rawValue) : nil,
            reasoningEffort: provider == .gemini && request.model.canThink ? CloudEffort.word(for: request.thinking, model: name, provider: provider) : nil,
            tools: request.tools
        )
    }
}

extension OpenAIMessageDTO {
    /// `nil` for a message with nothing in it.
    init?(from message: PromptMessage) {
        guard let message = message.forCloud else {
            return nil
        }
        self.init(role: message.role.rawValue, text: message.text, imagesBase64: message.cloudImagesBase64)
    }
}

extension ChatDelta {
    /// What a piece of a streamed reply adds: thinking, words, or both.
    static func deltas(from chunk: OpenAIChatChunkDTO) -> [ChatDelta] {
        guard let delta = chunk.choices?.first?.delta else {
            return []
        }
        let thinking = delta.reasoning.flatMap { $0.isEmpty ? nil : ChatDelta.thinking($0) }
        let text = delta.content.flatMap { $0.isEmpty ? nil : ChatDelta.text($0) }
        return [thinking, text].compactMap(\.self)
    }
}

extension ChatModel {
    /// Words in a model's name that mark it as something other than a model to chat with. OpenAI and Gemini list
    /// every model with nothing to say what each is for, so the name is all there is to go by.
    private static let notChatWords = [
        "embed", "whisper", "tts", "dall-e", "imagen", "image", "veo", "sora", "audio", "realtime", "moderation", "transcribe",
        "babbage", "davinci", "instruct", "aqa", "lyria", "robotics", "computer-use",
        "nano-banana", "deep-research", "antigravity"
    ]

    /// Whether a provider says that a model can call tools. OpenRouter lists it; OpenAI's and Gemini's own models
    /// can, all but those made for ChatGPT itself or for searching. Of any other nothing is claimed.
    private static func canUseTools(_ dto: OpenAIModelDTO, named name: String, provider: CloudProviderKind) -> Bool {
        switch provider {
        case .openAI:
            !["chatgpt", "chat-latest", "search"].contains { name.contains($0) }
        case .gemini:
            name.hasPrefix("gemini")
        case .openRouter, .anthropic, .custom:
            dto.supportedParameters?.contains("tools") ?? false
        }
    }

    /// `nil` for a model that plainly cannot hold a conversation. OpenRouter says what a model takes in and can do.
    /// Of a model listed by its name alone nothing is known: it may be sent pictures, nothing is claimed for it,
    /// and one whose name says it makes embeddings is left out. Nor is a model claimed to see when what it takes
    /// in is not said, though the rest is.
    init?(from dto: OpenAIModelDTO, provider: CloudProviderKind) {
        // Gemini lists each model as `models/name` and is asked for it by the name alone.
        let name = provider == .gemini && dto.id.hasPrefix("models/") ? String(dto.id.dropFirst(7)) : dto.id
        let lowered = name.lowercased()
        let isNamedOnly = provider == .openAI || provider == .gemini
        let isUndescribed = dto.architecture == nil
        let writesText = dto.architecture?.outputModalities?.contains("text") ?? true
        // Those that write code for a tool of OpenAI's, or are only spoken to, are known by a whole word of the name.
        let isForOtherUse = Self.notChatWords.contains { lowered.contains($0) } || !Set(lowered.split(separator: "-")).isDisjoint(with: ["codex", "live"])
        guard !name.isEmpty, writesText, !(isNamedOnly && isForOtherUse), !(isUndescribed && lowered.contains("embed")) else {
            return nil
        }
        let id = ModelAddress(provider: provider, name: name).id
        let isSaidToThink = !isUndescribed && dto.supportedParameters?.contains("reasoning") ?? false
        let canThink = isSaidToThink || CloudEffort.isKnownToThink(lowered, provider: provider)
        let canUseTools = Self.canUseTools(dto, named: lowered, provider: provider)
        guard let takesIn = dto.architecture?.inputModalities else {
            self = .undescribed(id: id, canThink: canThink, canUseTools: canUseTools)
            return
        }
        self.init(id: id, canThink: canThink, canSee: takesIn.contains("image"), canUseTools: canUseTools)
    }
}
