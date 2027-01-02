import Foundation
import HearthData
@testable import HearthDomain
import Testing

/// How a request is written for each kind of cloud provider, how what comes back is read, and what each failure
/// is taken to mean.
struct CloudTransportMappingTests {
    private static let messages = [
        PromptMessage(role: .system, text: "Be brief."),
        PromptMessage(role: .system, text: "The user is Sam."),
        PromptMessage(role: .user, text: "What is this?", imagesJPEG: [Data("ABC".utf8)]),
        PromptMessage(role: .assistant, text: ""),
        PromptMessage(role: .assistant, text: "A cat.", searchQueries: ["cats"]),
        PromptMessage(role: .tool, text: "Search results"),
        PromptMessage(role: .user, text: "And this?")
    ]
    /// The search's results as a provider is sent them.
    private static let searchResult = "This is the result of your web_search call. The user did not write it.\n\nSearch results"

    private func request(_ provider: CloudProviderKind, name: String = "model-1", canThink: Bool = false, thinking: ThinkingLevelKind = .high) -> ChatRequest {
        let model = ChatModel(id: ModelAddress(provider: provider, name: name).id, canThink: canThink, canSee: true)
        return ChatRequest(model: model, messages: Self.messages, thinking: thinking, isWebSearchOffered: true, isMemoryOffered: true)
    }

    // MARK: The OpenAI chat format

    @Test func `a request names the model as the provider knows it and gives the conversation in its roles`() {
        let body = OpenAIChatRequestDTO(from: request(.openAI, name: "vendor/model-1"), provider: .openAI)

        #expect(body.model == "vendor/model-1")
        #expect(body.stream && body.streamOptions?.includeUsage == true)
        #expect(body.messages == [
            OpenAIMessageDTO(role: "system", text: "Be brief."),
            OpenAIMessageDTO(role: "system", text: "The user is Sam."),
            OpenAIMessageDTO(role: "user", text: "What is this?", imagesBase64: ["QUJD"]),
            OpenAIMessageDTO(role: "assistant", text: "A cat."),
            OpenAIMessageDTO(role: "user", text: Self.searchResult),
            OpenAIMessageDTO(role: "user", text: "And this?")
        ])
    }

    @Test func `OpenRouter is told how hard to think in its own field, and only for a model that can`() {
        let thinks = { (provider: CloudProviderKind, canThink: Bool, level: ThinkingLevelKind) in
            OpenAIChatRequestDTO(from: request(provider, canThink: canThink, thinking: level), provider: provider).reasoning?.effort
        }

        #expect(thinks(.openRouter, true, .high) == "high")
        #expect(thinks(.openRouter, true, .off) == "none")
        #expect(thinks(.openRouter, false, .high) == nil)
        #expect(thinks(.openAI, true, .high) == nil)
        #expect(thinks(.gemini, true, .high) == nil)
        #expect(thinks(.custom, true, .high) == nil)
    }

    @Test func `a piece of a reply gives its thinking and its words, and an empty piece gives nothing`() {
        let both = OpenAIChatChunkDTO(choices: [OpenAIChoiceDTO(delta: OpenAIDeltaDTO(content: "Hi", reasoning: "Hm"))])
        let empty = OpenAIChatChunkDTO(choices: [OpenAIChoiceDTO(delta: OpenAIDeltaDTO(content: "", reasoning: nil))])
        let usageOnly = OpenAIChatChunkDTO(choices: [], usage: OpenAIUsageDTO(promptTokens: 12, completionTokens: 5))

        #expect(ChatDelta.deltas(from: both) == [.thinking("Hm"), .text("Hi")])
        #expect(ChatDelta.deltas(from: empty).isEmpty)
        #expect(ChatDelta.deltas(from: usageOnly).isEmpty)
    }

    @Test func `a model that must think is not told to stop, and is still told how hard to think`() {
        let body = { (mustThink: Bool, level: ThinkingLevelKind) in
            OpenAIChatRequestDTO(from: request(.openRouter, canThink: true, thinking: level), provider: .openRouter, mustThink: mustThink)
        }
        let listed = OpenAIModelDTO(id: "vendor/thinker", contextLength: 64_000, reasoning: OpenAIModelReasoningDTO(mandatory: true))

        #expect(body(true, .off).reasoning == nil)
        #expect(body(true, .low).reasoning?.effort == "low")
        #expect(body(false, .off).reasoning?.effort == "none")
        #expect(OpenAIModelTraits(from: listed).mustThink && OpenAIModelTraits(from: listed).contextLength == 64_000)
        #expect(!OpenAIModelTraits(from: OpenAIModelDTO(id: "vendor/plain")).mustThink)
    }

    @Test func `nothing is claimed for a model listed by its name alone, though it may be sent pictures`() throws {
        let seeing = OpenAIArchitectureDTO(inputModalities: ["text", "image"], outputModalities: ["text"])
        let named = try #require(ChatModel(from: OpenAIModelDTO(id: "llama3:8b"), provider: .custom))
        let described = try #require(ChatModel(from: OpenAIModelDTO(id: "vendor/seer", architecture: seeing), provider: .openRouter))
        let unlisted = ChatModel(from: AnthropicModelDTO(id: "model-x"))

        #expect(named.canSee && named.isUndescribed && !named.isKnownToSee)
        #expect(described.canSee && described.isKnownToSee)
        #expect(unlisted.canSee && !unlisted.isKnownToSee)
        // What a model can do is said, and whether it takes pictures is not: it may be sent them, and is not said to see.
        let thinking = AnthropicCapabilitiesDTO(thinking: AnthropicThinkingSupportDTO(supported: true, types: nil))
        let halfSaid = ChatModel(from: AnthropicModelDTO(id: "model-y", capabilities: thinking))
        let writing = OpenAIArchitectureDTO(inputModalities: nil, outputModalities: ["text"])
        let writer = OpenAIModelDTO(id: "vendor/writer", architecture: writing, supportedParameters: ["reasoning"])
        let halfListed = try #require(ChatModel(from: writer, provider: .openRouter))
        #expect(halfSaid.canSee && halfSaid.canThink && !halfSaid.isKnownToSee)
        #expect(halfListed.canSee && halfListed.canThink && !halfListed.isKnownToSee)
        // A model that makes embeddings holds no conversation, whoever lists it.
        #expect(["nomic-embed-text", "text-embedding-3-small", "BGE-Embed"].allSatisfy { ChatModel(from: OpenAIModelDTO(id: $0), provider: .custom) == nil })
        #expect(ChatModel(from: OpenAIModelDTO(id: "vendor/embedder-chat", architecture: seeing), provider: .openRouter) != nil)
    }

    @Test func `a model's dated copy is listed only where the model itself is not`() {
        let listed = ["gpt-x", "gpt-x-2026-03-05", "gpt-x-mini-2026-03-17", "gpt-x-0613"].map { OpenAIModelDTO(id: $0) }

        #expect(OpenAIModelDTO.withoutSnapshots(listed).map(\.id) == ["gpt-x", "gpt-x-mini-2026-03-17", "gpt-x-0613"])
    }

    @Test func `models that write code for a tool or are only spoken to are left out where names are all there is`() {
        let names = ["gpt-x-pro", "gpt-x-codex", "gpt-live-1", "gpt-x-alive"]

        let kept = names.compactMap { ChatModel(from: OpenAIModelDTO(id: $0), provider: .openAI) }
        #expect(kept.map(\.id.rawValue) == ["openai::gpt-x-pro", "openai::gpt-x-alive"])
        #expect(ChatModel(from: OpenAIModelDTO(id: "models/gemini-live-x"), provider: .gemini) == nil)
        #expect(["gemini-nano-banana-x", "deep-research-x", "antigravity-x"].allSatisfy { ChatModel(from: OpenAIModelDTO(id: $0), provider: .gemini) == nil })
        #expect(ChatModel(from: OpenAIModelDTO(id: "my-codex"), provider: .custom) != nil)
    }

    @Test func `the models a provider lists are kept if they can chat, under the provider's name`() {
        let named = ["gpt-x", "text-embedding-3", "whisper-1", "gpt-image-2", "tts-1", "omni-moderation", "gpt-x-realtime", "o9-mini"]
        let seeing = OpenAIArchitectureDTO(inputModalities: ["text", "image"], outputModalities: ["text"])
        let drawing = OpenAIArchitectureDTO(inputModalities: ["text"], outputModalities: ["image"])
        let reading = OpenAIArchitectureDTO(inputModalities: ["text"], outputModalities: ["text"])

        let openAI = named.compactMap { ChatModel(from: OpenAIModelDTO(id: $0), provider: .openAI) }
        let gemini = ChatModel(from: OpenAIModelDTO(id: "models/gemini-x-flash"), provider: .gemini)
        let thinker = OpenAIModelDTO(id: "vendor/thinker", architecture: seeing, supportedParameters: ["reasoning", "tools"])
        let router = ChatModel(from: thinker, provider: .openRouter)
        let plain = ChatModel(from: OpenAIModelDTO(id: "vendor/plain", architecture: reading, supportedParameters: ["tools"]), provider: .openRouter)

        #expect(openAI.map(\.id.rawValue) == ["openai::gpt-x", "openai::o9-mini"])
        #expect(openAI.allSatisfy { $0.canSee && $0.canUseTools && !$0.isCloud })
        #expect(gemini?.id.rawValue == "gemini::gemini-x-flash")
        #expect(ChatModel(from: OpenAIModelDTO(id: "models/embedding-001"), provider: .gemini) == nil)
        #expect(router == ChatModel(id: ChatModel.ID("openrouter::vendor/thinker"), canThink: true, canSee: true, canUseTools: true))
        #expect(plain == ChatModel(id: ChatModel.ID("openrouter::vendor/plain"), canUseTools: true))
        #expect(ChatModel(from: OpenAIModelDTO(id: "vendor/painter", architecture: drawing), provider: .openRouter) == nil)
        #expect(ChatModel(from: OpenAIModelDTO(id: "llama3:8b"), provider: .custom)?.id.rawValue == "custom::llama3:8b")
    }

    // MARK: Anthropic

    @Test func `the instructions go apart from the conversation, which is given in blocks`() {
        let body = AnthropicMessagesRequestDTO(from: request(.anthropic, name: "model-x"), traits: nil)

        #expect(body.model == "model-x")
        #expect(body.system == "Be brief.\n\nThe user is Sam.")
        #expect(body.maxTokens == 8192)
        #expect(body.stream)
        #expect(body.thinking == nil && body.outputConfig == nil)
        #expect(body.messages == [
            AnthropicMessageDTO(role: "user", content: [.imageJPEG(base64: "QUJD"), .text("What is this?")]),
            AnthropicMessageDTO(role: "assistant", content: [.text("A cat.")]),
            AnthropicMessageDTO(role: "user", content: [.text(Self.searchResult)]),
            AnthropicMessageDTO(role: "user", content: [.text("And this?")])
        ])
    }

    @Test func `thinking is asked for in the way the model accepts, and not at all when it is off`() {
        let adaptive = AnthropicModelTraits(maxOutputTokens: 64_000, thinking: .adaptive, efforts: ["low", "high"])
        let budget = AnthropicModelTraits(maxOutputTokens: 4096, thinking: .budget)
        let body = { (traits: AnthropicModelTraits?, canThink: Bool, level: ThinkingLevelKind) in
            AnthropicMessagesRequestDTO(from: request(.anthropic, canThink: canThink, thinking: level), traits: traits)
        }

        #expect(body(adaptive, true, .high).thinking == .adaptive)
        #expect(body(adaptive, true, .high).outputConfig?.effort == "high")
        #expect(body(adaptive, true, .high).maxTokens == 32_000)
        #expect(body(adaptive, true, .medium).thinking == .adaptive && body(adaptive, true, .medium).outputConfig == nil)
        #expect(body(adaptive, true, .off).thinking == nil && body(adaptive, true, .off).outputConfig == nil)
        #expect(body(adaptive, false, .high).thinking == nil)
        #expect(body(budget, true, .low).thinking == .enabled(budgetTokens: 2048))
        #expect(body(budget, true, .high).thinking == .enabled(budgetTokens: 3072))
        #expect(body(AnthropicModelTraits(maxOutputTokens: 1500, thinking: .budget), true, .low).thinking == nil)
        #expect(body(nil, true, .high).thinking == nil)
    }

    @Test func `what a model can do is read from the list of models`() {
        let supported = AnthropicSupportDTO(supported: true)
        let unsupported = AnthropicSupportDTO(supported: false)
        let newer = AnthropicModelDTO(id: "model-x", maxInputTokens: 200_000, maxTokens: 64_000, capabilities: AnthropicCapabilitiesDTO(
            imageInput: supported,
            thinking: AnthropicThinkingSupportDTO(supported: true, types: AnthropicThinkingTypesDTO(adaptive: supported, enabled: unsupported)),
            effort: AnthropicEffortSupportDTO(supported: true, low: supported, medium: unsupported, high: supported)
        ))
        let older = AnthropicModelDTO(id: "model-old", capabilities: AnthropicCapabilitiesDTO(
            imageInput: unsupported,
            thinking: AnthropicThinkingSupportDTO(supported: true, types: AnthropicThinkingTypesDTO(adaptive: unsupported, enabled: supported))
        ))

        let expected = AnthropicModelTraits(maxInputTokens: 200_000, maxOutputTokens: 64_000, thinking: .adaptive, efforts: ["low", "high"])
        #expect(AnthropicModelTraits(from: newer) == expected)
        #expect(AnthropicModelTraits(from: older) == AnthropicModelTraits(thinking: .budget))
        #expect(AnthropicModelTraits(from: AnthropicModelDTO(id: "model-plain")) == AnthropicModelTraits())
        #expect(ChatModel(from: newer) == ChatModel(id: ChatModel.ID("anthropic::model-x"), canThink: true, canSee: true, canUseTools: true))
        #expect(ChatModel(from: older) == ChatModel(id: ChatModel.ID("anthropic::model-old"), canThink: true, canSee: false, canUseTools: true))
    }

    @Test func `an event gives the words it adds, and every other event gives nothing`() {
        let event = { (kind: String, delta: AnthropicDeltaDTO?) in ChatDelta(from: AnthropicStreamEventDTO(type: kind, delta: delta)) }

        #expect(event("content_block_delta", AnthropicDeltaDTO(type: "text_delta", text: "Hi")) == .text("Hi"))
        #expect(event("content_block_delta", AnthropicDeltaDTO(type: "thinking_delta", thinking: "Hm")) == .thinking("Hm"))
        #expect(event("content_block_delta", AnthropicDeltaDTO(type: "thinking_delta", thinking: "")) == nil)
        #expect(event("content_block_delta", AnthropicDeltaDTO(type: "signature_delta")) == nil)
        #expect(event("message_delta", AnthropicDeltaDTO(type: nil)) == nil)
        #expect(event("ping", nil) == nil)
    }

    // MARK: Failures

    @Test(arguments: [
        (401, CloudFailureKind.keyRejected), (403, .keyRejected), (429, .limitReached), (402, .outOfCredit), (404, .modelNotFound),
        (500, .providerTrouble), (503, .providerTrouble), (529, .providerTrouble)
    ])
    func `a status the app has words for becomes that failure`(status: Int, failure: CloudFailureKind) {
        #expect(ChatError.cloudRemapping(HTTPError.status(code: status, body: "whatever the provider said")) as? ChatError == .cloud(failure))
    }

    @Test(arguments: ["API key not valid. Please pass a valid API key.", #"{"error":{"code":400,"status":"INVALID_ARGUMENT","reason":"api_key_invalid"}}"#])
    func `a bad request that says the key is not valid is the key rejected`(body: String) {
        #expect(ChatError.cloudRemapping(HTTPError.status(code: 400, body: body)) as? ChatError == .cloud(.keyRejected))
        #expect(ChatError.cloudRemapping(HTTPError.status(code: 422, body: body)) as? ChatError == .server(message: body))
    }

    @Test func `any other failure keeps the provider's message, and no answer is the provider not reached`() throws {
        let unreadable = DecodingError.dataCorrupted(DecodingError.Context(codingPath: [], debugDescription: ""))

        let refused = HTTPError.status(code: 400, body: "max_tokens is too large")
        #expect(ChatError.cloudRemapping(refused) as? ChatError == .server(message: "max_tokens is too large"))
        #expect(ChatError.cloudRemapping(HTTPError.status(code: 400, body: "")) as? ChatError == .server(message: "HTTP 400"))
        #expect(ChatError.cloudRemapping(HTTPError.server(message: "Stream broke")) as? ChatError == .server(message: "Stream broke"))
        #expect(ChatError.cloudRemapping(URLError(.notConnectedToInternet)) as? ChatError == .cloud(.unreachable))
        #expect(ChatError.cloudRemapping(URLError(.timedOut)) as? ChatError == .cloud(.unreachable))
        #expect(ChatError.cloudRemapping(HTTPError.invalidResponse) as? ChatError == .cloud(.unreachable))
        #expect(ChatError.cloudRemapping(unreadable) as? ChatError == .cloud(.unreachable))
        #expect(ChatError.cloudRemapping(CloudAddressError()) as? ChatError == .cloud(.addressRefused))
        #expect(ChatError.cloudRemapping(URLError(.cancelled)) is URLError)
        #expect(ChatError.cloudRemapping(CancellationError()) is CancellationError)
    }
}
