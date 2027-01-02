import Foundation

// Anthropic's Messages API, as far as the app sends and reads it.

/// A request for a reply.
public struct AnthropicMessagesRequestDTO: Encodable, Sendable, Equatable {
    public let model: String
    /// The most the model may write, thinking included. The API requires it.
    public let maxTokens: Int
    /// The instructions, which this API takes apart from the conversation.
    public let system: String?
    public let messages: [AnthropicMessageDTO]
    public let stream: Bool
    public let thinking: AnthropicThinkingDTO?
    public let outputConfig: AnthropicOutputConfigDTO?
    public let tools: [AnthropicToolDTO]?

    enum CodingKeys: String, CodingKey {
        case model, system, messages, stream, thinking, tools
        case maxTokens = "max_tokens"
        case outputConfig = "output_config"
    }

    public init(
        model: String,
        maxTokens: Int,
        system: String?,
        messages: [AnthropicMessageDTO],
        thinking: AnthropicThinkingDTO? = nil,
        effort: String? = nil,
        tools: [AnthropicToolDTO]? = nil
    ) {
        self.model = model
        self.maxTokens = maxTokens
        self.system = system
        self.messages = messages
        self.stream = true
        self.thinking = thinking
        self.outputConfig = effort.map(AnthropicOutputConfigDTO.init(effort:))
        self.tools = tools
    }
}

/// A tool offered to the model.
public struct AnthropicToolDTO: Encodable, Sendable, Equatable {
    public let name: String
    public let description: String
    public let inputSchema: OllamaToolParametersDTO

    enum CodingKeys: String, CodingKey {
        case name, description
        case inputSchema = "input_schema"
    }

    public init(from tool: OllamaToolDTO) {
        name = tool.function.name
        description = tool.function.description
        inputSchema = tool.function.parameters
    }
}

public struct AnthropicMessageDTO: Encodable, Sendable, Equatable {
    public let role: String
    public let content: [AnthropicContentBlockDTO]

    public init(role: String, content: [AnthropicContentBlockDTO]) {
        self.role = role
        self.content = content
    }
}

/// A part of a message: words, or a picture.
public struct AnthropicContentBlockDTO: Encodable, Sendable, Equatable {
    public let type: String
    public let text: String?
    public let source: AnthropicImageSourceDTO?

    public static func text(_ text: String) -> AnthropicContentBlockDTO {
        AnthropicContentBlockDTO(type: "text", text: text, source: nil)
    }

    public static func imageJPEG(base64: String) -> AnthropicContentBlockDTO {
        AnthropicContentBlockDTO(type: "image", text: nil, source: AnthropicImageSourceDTO(type: "base64", mediaType: "image/jpeg", data: base64))
    }
}

public struct AnthropicImageSourceDTO: Encodable, Sendable, Equatable {
    public let type: String
    public let mediaType: String
    public let data: String

    enum CodingKeys: String, CodingKey {
        case type, data
        case mediaType = "media_type"
    }
}

/// How the model is to think. `adaptive` leaves the amount to the model and asks to be shown a summary of it;
/// `enabled`, for models from before that, sets an allowance of tokens.
public struct AnthropicThinkingDTO: Encodable, Sendable, Equatable {
    public let type: String
    public let budgetTokens: Int?
    public let display: String?

    enum CodingKeys: String, CodingKey {
        case type, display
        case budgetTokens = "budget_tokens"
    }

    public static let adaptive = AnthropicThinkingDTO(type: "adaptive", budgetTokens: nil, display: "summarized")

    public static func enabled(budgetTokens: Int) -> AnthropicThinkingDTO {
        AnthropicThinkingDTO(type: "enabled", budgetTokens: budgetTokens, display: nil)
    }
}

public struct AnthropicOutputConfigDTO: Encodable, Sendable, Equatable {
    public let effort: String
}

/// One event of a streamed reply. Its `type` says which of the other fields it carries.
public struct AnthropicStreamEventDTO: Decodable, Sendable, Equatable {
    public let type: String
    /// On `message_start`: the reply so far, of which the token counts are read.
    public let message: AnthropicStreamMessageDTO?
    /// On `content_block_delta`: the words added. On `message_delta`: nothing the app reads.
    public let delta: AnthropicDeltaDTO?
    /// On `content_block_start`: what the block is, and the tool's name when it is a tool call.
    public let contentBlock: AnthropicBlockStartDTO?
    /// On `message_delta`: the token counts so far.
    public let usage: AnthropicUsageDTO?
    /// On `error`: what went wrong in the middle of the reply.
    public let error: AnthropicErrorDTO?

    enum CodingKeys: String, CodingKey {
        case type, message, delta, usage, error
        case contentBlock = "content_block"
    }

    public init(
        type: String,
        message: AnthropicStreamMessageDTO? = nil,
        delta: AnthropicDeltaDTO? = nil,
        contentBlock: AnthropicBlockStartDTO? = nil,
        usage: AnthropicUsageDTO? = nil,
        error: AnthropicErrorDTO? = nil
    ) {
        self.type = type
        self.message = message
        self.delta = delta
        self.contentBlock = contentBlock
        self.usage = usage
        self.error = error
    }
}

public struct AnthropicBlockStartDTO: Decodable, Sendable, Equatable {
    public let type: String
    public let name: String?

    public init(type: String, name: String? = nil) {
        self.type = type
        self.name = name
    }
}

public struct AnthropicStreamMessageDTO: Decodable, Sendable, Equatable {
    public let usage: AnthropicUsageDTO?

    public init(usage: AnthropicUsageDTO?) {
        self.usage = usage
    }
}

public struct AnthropicDeltaDTO: Decodable, Sendable, Equatable {
    public let type: String?
    public let text: String?
    public let thinking: String?
    /// More of a tool call's arguments, which are JSON written as text.
    public let partialJSON: String?

    enum CodingKeys: String, CodingKey {
        case type, text, thinking
        case partialJSON = "partial_json"
    }

    public init(type: String?, text: String? = nil, thinking: String? = nil, partialJSON: String? = nil) {
        self.type = type
        self.text = text
        self.thinking = thinking
        self.partialJSON = partialJSON
    }
}

public struct AnthropicUsageDTO: Decodable, Sendable, Equatable {
    public let inputTokens: Int?
    public let outputTokens: Int?
    public let cacheCreationInputTokens: Int?
    public let cacheReadInputTokens: Int?

    enum CodingKeys: String, CodingKey {
        case inputTokens = "input_tokens"
        case outputTokens = "output_tokens"
        case cacheCreationInputTokens = "cache_creation_input_tokens"
        case cacheReadInputTokens = "cache_read_input_tokens"
    }

    public init(inputTokens: Int? = nil, outputTokens: Int? = nil, cacheCreationInputTokens: Int? = nil, cacheReadInputTokens: Int? = nil) {
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.cacheCreationInputTokens = cacheCreationInputTokens
        self.cacheReadInputTokens = cacheReadInputTokens
    }

    /// Everything the model was given to read, however it was counted; `nil` when nothing was said of it.
    public var promptTokens: Int? {
        guard let inputTokens else {
            return nil
        }
        return inputTokens + (cacheCreationInputTokens ?? 0) + (cacheReadInputTokens ?? 0)
    }
}

public struct AnthropicErrorDTO: Decodable, Sendable, Equatable {
    public let type: String?
    public let message: String?

    public init(type: String?, message: String?) {
        self.type = type
        self.message = message
    }
}

/// One page of the list of models.
struct AnthropicModelListDTO: Decodable, Sendable {
    let data: [AnthropicModelDTO]
    let hasMore: Bool?
    let lastID: String?

    enum CodingKeys: String, CodingKey {
        case data
        case hasMore = "has_more"
        case lastID = "last_id"
    }
}

/// One model, with what the API says it can do.
public struct AnthropicModelDTO: Decodable, Sendable, Equatable {
    public let id: String
    public let maxInputTokens: Int?
    /// The most the model can write in one reply.
    public let maxTokens: Int?
    public let capabilities: AnthropicCapabilitiesDTO?

    enum CodingKeys: String, CodingKey {
        case id, capabilities
        case maxInputTokens = "max_input_tokens"
        case maxTokens = "max_tokens"
    }

    public init(id: String, maxInputTokens: Int? = nil, maxTokens: Int? = nil, capabilities: AnthropicCapabilitiesDTO? = nil) {
        self.id = id
        self.maxInputTokens = maxInputTokens
        self.maxTokens = maxTokens
        self.capabilities = capabilities
    }
}

public struct AnthropicCapabilitiesDTO: Decodable, Sendable, Equatable {
    public let imageInput: AnthropicSupportDTO?
    public let thinking: AnthropicThinkingSupportDTO?
    public let effort: AnthropicEffortSupportDTO?

    enum CodingKeys: String, CodingKey {
        case thinking, effort
        case imageInput = "image_input"
    }

    public init(imageInput: AnthropicSupportDTO? = nil, thinking: AnthropicThinkingSupportDTO? = nil, effort: AnthropicEffortSupportDTO? = nil) {
        self.imageInput = imageInput
        self.thinking = thinking
        self.effort = effort
    }
}

public struct AnthropicSupportDTO: Decodable, Sendable, Equatable {
    public let supported: Bool?

    public init(supported: Bool?) {
        self.supported = supported
    }
}

public struct AnthropicThinkingSupportDTO: Decodable, Sendable, Equatable {
    public let supported: Bool?
    public let types: AnthropicThinkingTypesDTO?

    public init(supported: Bool?, types: AnthropicThinkingTypesDTO?) {
        self.supported = supported
        self.types = types
    }
}

public struct AnthropicThinkingTypesDTO: Decodable, Sendable, Equatable {
    public let adaptive: AnthropicSupportDTO?
    public let enabled: AnthropicSupportDTO?

    public init(adaptive: AnthropicSupportDTO?, enabled: AnthropicSupportDTO?) {
        self.adaptive = adaptive
        self.enabled = enabled
    }
}

public struct AnthropicEffortSupportDTO: Decodable, Sendable, Equatable {
    public let supported: Bool?
    public let low: AnthropicSupportDTO?
    public let medium: AnthropicSupportDTO?
    public let high: AnthropicSupportDTO?

    public init(supported: Bool?, low: AnthropicSupportDTO? = nil, medium: AnthropicSupportDTO? = nil, high: AnthropicSupportDTO? = nil) {
        self.supported = supported
        self.low = low
        self.medium = medium
        self.high = high
    }
}
