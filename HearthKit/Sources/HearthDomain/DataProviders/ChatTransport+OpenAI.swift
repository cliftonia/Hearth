import Foundation
import HearthData
import os

public extension ChatTransport {
    /// A service that speaks the OpenAI chat format: OpenAI, Gemini through its compatible address, OpenRouter, or
    /// one the user runs. `provider` says which, for the few things they do differently.
    ///
    /// Tools are not offered and Ollama's own options are not sent. The token counts are the service's; the time
    /// is the app's own, from the request being sent to the reply ending, since the format gives none.
    static func openAICompatible(
        _ provider: CloudProviderKind,
        service: OpenAIChatService = OpenAIChatService(),
        now: @escaping @Sendable () -> Date = { Date() }
    ) -> ChatTransport {
        let traits = OSAllocatedUnfairLock<[ChatModel.ID: OpenAIModelTraits]>(initialState: [:])
        let stream: @Sendable (ChatEndpoint, ChatRequest) -> AsyncThrowingStream<ChatDelta, any Error> = { endpoint, request in
            let mustThink = traits.withLock { $0[request.model.id]?.mustThink } ?? false
            let body = OpenAIChatRequestDTO(from: request, provider: provider, mustThink: mustThink)
            return timedReply(now: now) { yield in
                var usage: OpenAIUsageDTO?
                for try await chunk in service.streamChat(endpoint: endpoint, request: body) {
                    ChatDelta.deltas(from: chunk).forEach(yield)
                    usage = chunk.usage ?? usage
                }
                return usage.map { (prompt: $0.promptTokens, output: $0.completionTokens) }
            }
        }
        return ChatTransport(
            fetchModels: { endpoint in
                do {
                    let listed = try await service.fetchModels(endpoint: endpoint)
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

// MARK: - Mapping to and from the service's types

extension OpenAIChatRequestDTO {
    /// The conversation as the service takes it. Only OpenRouter is told how hard to think, and only for a model it
    /// says can: the others each have their own values for it and refuse the ones they do not know.
    ///
    /// - Parameter mustThink: Whether the model refuses to be told not to think. With thinking off, such a model is
    ///   told nothing of thinking and thinks as it will.
    init(from request: ChatRequest, provider: CloudProviderKind, mustThink: Bool = false) {
        let thinks = provider == .openRouter && request.model.canThink && !(mustThink && request.thinking == .off)
        self.init(
            model: ModelAddress(id: request.model.id).name,
            messages: request.messages.compactMap(OpenAIMessageDTO.init(from:)),
            reasoning: thinks ? OpenAIReasoningDTO(effort: request.thinking == .off ? "none" : request.thinking.rawValue) : nil
        )
    }
}

extension OpenAIMessageDTO {
    /// `nil` for a message with nothing in it. What a tool found is given as the user's, since no tools are offered
    /// here for it to answer.
    init?(from message: PromptMessage) {
        guard !message.text.isEmpty || !message.imagesJPEG.isEmpty else {
            return nil
        }
        self.init(
            role: message.role == .tool ? PromptRole.user.rawValue : message.role.rawValue,
            text: message.text,
            imagesBase64: message.role == .user ? message.imagesJPEG.map { $0.base64EncodedString() } : []
        )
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
        "babbage", "davinci", "instruct", "aqa", "lyria", "robotics", "computer-use"
    ]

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
        let isNotForChat = (isNamedOnly && Self.notChatWords.contains { lowered.contains($0) }) || (isUndescribed && lowered.contains("embed"))
        guard !name.isEmpty, writesText, !isNotForChat else {
            return nil
        }
        let id = ModelAddress(provider: provider, name: name).id
        let canThink = !isUndescribed && dto.supportedParameters?.contains("reasoning") ?? false
        guard let takesIn = dto.architecture?.inputModalities else {
            self = .undescribed(id: id, canThink: canThink)
            return
        }
        self.init(id: id, canThink: canThink, canSee: takesIn.contains("image"))
    }
}
