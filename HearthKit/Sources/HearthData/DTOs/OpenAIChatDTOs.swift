import Foundation

// The chat completions wire format that OpenAI began and many services now speak: OpenAI itself, Google's Gemini
// through its compatible address, OpenRouter, and servers a user runs themselves. Only what the app sends and
// reads is described; everything a service adds beyond it is ignored.

/// A request for a reply.
public struct OpenAIChatRequestDTO: Encodable, Sendable, Equatable {
    public let model: String
    public let messages: [OpenAIMessageDTO]
    public let stream: Bool
    /// Asks for the token counts in the last piece of a streamed reply.
    public let streamOptions: OpenAIStreamOptionsDTO?
    /// OpenRouter's way of saying how hard a model should think. Left out for services that do not have it.
    public let reasoning: OpenAIReasoningDTO?
    /// Gemini's way of saying the same.
    public let reasoningEffort: String?
    /// The tools offered, in the form Ollama took from this format.
    public let tools: [OllamaToolDTO]?

    enum CodingKeys: String, CodingKey {
        case model, messages, stream, reasoning, tools
        case streamOptions = "stream_options"
        case reasoningEffort = "reasoning_effort"
    }

    /// A reply is always asked for as a stream, with its token counts in the last piece.
    public init(
        model: String,
        messages: [OpenAIMessageDTO],
        reasoning: OpenAIReasoningDTO? = nil,
        reasoningEffort: String? = nil,
        tools: [OllamaToolDTO]? = nil
    ) {
        self.model = model
        self.messages = messages
        self.stream = true
        self.streamOptions = OpenAIStreamOptionsDTO(includeUsage: true)
        self.reasoning = reasoning
        self.reasoningEffort = reasoningEffort
        self.tools = tools
    }
}

public struct OpenAIStreamOptionsDTO: Encodable, Sendable, Equatable {
    public let includeUsage: Bool

    enum CodingKeys: String, CodingKey {
        case includeUsage = "include_usage"
    }
}

public struct OpenAIReasoningDTO: Encodable, Sendable, Equatable {
    /// `none` for no thinking at all, or `low`, `medium` or `high`. A model that must think refuses `none`, and
    /// is sent nothing of thinking in its place.
    public let effort: String

    public init(effort: String) {
        self.effort = effort
    }
}

/// One message of the conversation. Plain text is sent as a string; a message with pictures as a list of parts.
public struct OpenAIMessageDTO: Encodable, Sendable, Equatable {
    public let role: String
    public let text: String
    public let imagesBase64: [String]

    enum CodingKeys: String, CodingKey {
        case role, content
    }

    public init(role: String, text: String, imagesBase64: [String] = []) {
        self.role = role
        self.text = text
        self.imagesBase64 = imagesBase64
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(role, forKey: .role)
        guard !imagesBase64.isEmpty else {
            try container.encode(text, forKey: .content)
            return
        }
        let words = text.isEmpty ? [] : [OpenAIContentPartDTO(type: "text", text: text, imageURL: nil)]
        let pictures = imagesBase64.map { image in
            OpenAIContentPartDTO(type: "image_url", text: nil, imageURL: OpenAIImageURLDTO(url: "data:image/jpeg;base64,\(image)"))
        }
        try container.encode(words + pictures, forKey: .content)
    }
}

struct OpenAIContentPartDTO: Encodable, Sendable, Equatable {
    let type: String
    let text: String?
    let imageURL: OpenAIImageURLDTO?

    enum CodingKeys: String, CodingKey {
        case type, text
        case imageURL = "image_url"
    }
}

struct OpenAIImageURLDTO: Encodable, Sendable, Equatable {
    let url: String
}

/// One piece of a streamed reply.
public struct OpenAIChatChunkDTO: Decodable, Sendable, Equatable {
    public let choices: [OpenAIChoiceDTO]?
    /// The token counts, given in the last piece.
    public let usage: OpenAIUsageDTO?
    /// A failure reported in the middle of a reply, under a status that said all was well.
    public let error: OpenAIStreamErrorDTO?

    public init(choices: [OpenAIChoiceDTO]? = nil, usage: OpenAIUsageDTO? = nil, error: OpenAIStreamErrorDTO? = nil) {
        self.choices = choices
        self.usage = usage
        self.error = error
    }
}

public struct OpenAIChoiceDTO: Decodable, Sendable, Equatable {
    public let delta: OpenAIDeltaDTO?

    public init(delta: OpenAIDeltaDTO?) {
        self.delta = delta
    }
}

/// What a piece adds: words of the reply, or of the thinking before it, which services name in different ways.
public struct OpenAIDeltaDTO: Decodable, Sendable, Equatable {
    public let content: String?
    /// The thinking, whichever name the service gave it.
    public let reasoning: String?
    /// Pieces of the tool calls the model is making.
    public let toolCalls: [OpenAIToolCallPieceDTO]

    enum CodingKeys: String, CodingKey {
        case content, reasoning
        case toolCalls = "tool_calls"
        case reasoningContent = "reasoning_content"
        case reasoningDetails = "reasoning_details"
    }

    public init(content: String? = nil, reasoning: String? = nil, toolCalls: [OpenAIToolCallPieceDTO] = []) {
        self.content = content
        self.reasoning = reasoning
        self.toolCalls = toolCalls
    }

    /// Each field is read if it is text and passed over if it is anything else, so that a service's own way with
    /// one field does not lose the piece.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        content = try? container.decode(String.self, forKey: .content)
        let plain = [CodingKeys.reasoning, .reasoningContent].lazy
            .compactMap { try? container.decode(String.self, forKey: $0) }
            .first { !$0.isEmpty }
        let details = (try? container.decode([OpenAIReasoningDetailDTO].self, forKey: .reasoningDetails)) ?? []
        let detailed = details.compactMap(\.text).joined()
        reasoning = plain ?? (detailed.isEmpty ? nil : detailed)
        toolCalls = (try? container.decode([OpenAIToolCallPieceDTO].self, forKey: .toolCalls)) ?? []
    }
}

/// A piece of a tool call. The first names the tool, and it and those after it each add to the arguments, which are
/// JSON written as text.
public struct OpenAIToolCallPieceDTO: Decodable, Sendable, Equatable {
    public struct FunctionDTO: Decodable, Sendable, Equatable {
        public let name: String?
        public let arguments: String?
    }

    public let function: FunctionDTO?

    public init(name: String?, arguments: String?) {
        function = FunctionDTO(name: name, arguments: arguments)
    }
}

struct OpenAIReasoningDetailDTO: Decodable, Sendable {
    let text: String?
}

public struct OpenAIUsageDTO: Decodable, Sendable, Equatable {
    public let promptTokens: Int?
    public let completionTokens: Int?

    enum CodingKeys: String, CodingKey {
        case promptTokens = "prompt_tokens"
        case completionTokens = "completion_tokens"
    }

    public init(promptTokens: Int?, completionTokens: Int?) {
        self.promptTokens = promptTokens
        self.completionTokens = completionTokens
    }
}

public struct OpenAIStreamErrorDTO: Decodable, Sendable, Equatable {
    public let message: String?
    /// The status the failure stands for, where the service gives one as a number.
    public let code: Int?

    enum CodingKeys: String, CodingKey {
        case message, code
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        message = try? container.decode(String.self, forKey: .message)
        code = try? container.decode(Int.self, forKey: .code)
    }
}

/// The answer to asking a service for its models.
struct OpenAIModelListDTO: Decodable, Sendable {
    let data: [OpenAIModelDTO]
}

/// One model. Most services give the name alone; OpenRouter says what the model takes in, gives out and can do.
public struct OpenAIModelDTO: Decodable, Sendable, Equatable {
    public let id: String
    public let contextLength: Int?
    public let architecture: OpenAIArchitectureDTO?
    public let supportedParameters: [String]?
    /// OpenRouter's word on the model's thinking, where it gives one.
    public let reasoning: OpenAIModelReasoningDTO?

    enum CodingKeys: String, CodingKey {
        case id, architecture, reasoning
        case contextLength = "context_length"
        case supportedParameters = "supported_parameters"
    }

    public init(
        id: String,
        contextLength: Int? = nil,
        architecture: OpenAIArchitectureDTO? = nil,
        supportedParameters: [String]? = nil,
        reasoning: OpenAIModelReasoningDTO? = nil
    ) {
        self.id = id
        self.contextLength = contextLength
        self.architecture = architecture
        self.supportedParameters = supportedParameters
        self.reasoning = reasoning
    }

    /// The word on thinking is read if it has the form expected and passed over if it has any other, so that a
    /// service's own use of the field does not lose the list.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        contextLength = try container.decodeIfPresent(Int.self, forKey: .contextLength)
        architecture = try container.decodeIfPresent(OpenAIArchitectureDTO.self, forKey: .architecture)
        supportedParameters = try container.decodeIfPresent([String].self, forKey: .supportedParameters)
        reasoning = try? container.decode(OpenAIModelReasoningDTO.self, forKey: .reasoning)
    }
}

/// What OpenRouter says of a model's thinking.
public struct OpenAIModelReasoningDTO: Decodable, Sendable, Equatable {
    /// Whether the model always thinks, and refuses to be told not to.
    public let mandatory: Bool?

    public init(mandatory: Bool?) {
        self.mandatory = mandatory
    }
}

public struct OpenAIArchitectureDTO: Decodable, Sendable, Equatable {
    public let inputModalities: [String]?
    public let outputModalities: [String]?

    enum CodingKeys: String, CodingKey {
        case inputModalities = "input_modalities"
        case outputModalities = "output_modalities"
    }

    public init(inputModalities: [String]?, outputModalities: [String]?) {
        self.inputModalities = inputModalities
        self.outputModalities = outputModalities
    }
}
