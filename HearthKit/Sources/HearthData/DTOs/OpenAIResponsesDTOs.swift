import Foundation

// OpenAI's Responses API, as far as the app sends and reads it. Its newest models call tools here alone, and not
// through chat completions, which other services still speak.

/// A request for a reply. Nothing of it is kept by OpenAI to be continued from: each request carries the whole chat.
public struct OpenAIResponsesRequestDTO: Encodable, Sendable, Equatable {
    public let model: String
    public let input: [OpenAIResponsesMessageDTO]
    public let tools: [OpenAIResponsesToolDTO]?
    /// How hard to think; left out for a model that does not.
    public let reasoning: OpenAIReasoningDTO?
    public let stream: Bool
    public let store: Bool

    public init(model: String, input: [OpenAIResponsesMessageDTO], tools: [OpenAIResponsesToolDTO]? = nil, reasoning: OpenAIReasoningDTO? = nil) {
        self.model = model
        self.input = input
        self.tools = tools
        self.reasoning = reasoning
        self.stream = true
        self.store = false
    }
}

/// One message of the conversation. Plain text is sent as a string; a message with pictures as a list of parts.
public struct OpenAIResponsesMessageDTO: Encodable, Sendable, Equatable {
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
        let words = text.isEmpty ? [] : [OpenAIResponsesPartDTO(type: "input_text", text: text)]
        let pictures = imagesBase64.map { OpenAIResponsesPartDTO(type: "input_image", imageURL: "data:image/jpeg;base64,\($0)") }
        try container.encode(words + pictures, forKey: .content)
    }
}

private struct OpenAIResponsesPartDTO: Encodable {
    let type: String
    var text: String?
    var imageURL: String?

    enum CodingKeys: String, CodingKey {
        case type, text
        case imageURL = "image_url"
    }
}

/// A tool offered to the model.
public struct OpenAIResponsesToolDTO: Encodable, Sendable, Equatable {
    public let type: String
    public let name: String
    public let description: String
    public let parameters: OllamaToolParametersDTO
    /// Said outright, since the API otherwise takes every argument to be required.
    public let strict: Bool

    public init(from tool: OllamaToolDTO) {
        type = tool.type
        name = tool.function.name
        description = tool.function.description
        parameters = tool.function.parameters
        strict = false
    }
}

/// One event of a streamed reply. Its `type` says which of the other fields it carries.
public struct OpenAIResponsesEventDTO: Decodable, Sendable, Equatable {
    public let type: String
    /// The words added, on the events that add any.
    public let delta: String?
    /// On `response.output_item.done`: a finished part of the reply, such as a tool call.
    public let item: OpenAIResponsesItemDTO?
    /// On the events that end the reply: its token counts, or why it failed.
    public let response: OpenAIResponsesResultDTO?
    /// On `error`: what went wrong in the middle of the reply.
    public let error: OpenAIResponsesErrorDTO?

    enum CodingKeys: String, CodingKey {
        case type, delta, item, response, error
    }

    public init(type: String, delta: String? = nil, item: OpenAIResponsesItemDTO? = nil, response: OpenAIResponsesResultDTO? = nil) {
        self.type = type
        self.delta = delta
        self.item = item
        self.response = response
        self.error = nil
    }

    /// Each field is read if it has the form expected and passed over if it has any other, since kinds of event the
    /// app does not know use the same names for other things. An `error` gives its words beside its type or within.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        type = try container.decode(String.self, forKey: .type)
        delta = try? container.decode(String.self, forKey: .delta)
        item = try? container.decode(OpenAIResponsesItemDTO.self, forKey: .item)
        response = try? container.decode(OpenAIResponsesResultDTO.self, forKey: .response)
        let nested = try? container.decode(OpenAIResponsesErrorDTO.self, forKey: .error)
        error = nested ?? (type == "error" ? try? OpenAIResponsesErrorDTO(from: decoder) : nil)
    }
}

/// A finished part of a reply. Only a tool call has a name and arguments, which are JSON written as text.
public struct OpenAIResponsesItemDTO: Decodable, Sendable, Equatable {
    public let type: String
    public let name: String?
    public let arguments: String?

    public init(type: String, name: String? = nil, arguments: String? = nil) {
        self.type = type
        self.name = name
        self.arguments = arguments
    }
}

public struct OpenAIResponsesResultDTO: Decodable, Sendable, Equatable {
    public let usage: OpenAIResponsesUsageDTO?
    public let error: OpenAIResponsesErrorDTO?

    public init(usage: OpenAIResponsesUsageDTO?) {
        self.usage = usage
        self.error = nil
    }
}

public struct OpenAIResponsesUsageDTO: Decodable, Sendable, Equatable {
    public let inputTokens: Int?
    public let outputTokens: Int?

    enum CodingKeys: String, CodingKey {
        case inputTokens = "input_tokens"
        case outputTokens = "output_tokens"
    }

    public init(inputTokens: Int?, outputTokens: Int?) {
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
    }
}

public struct OpenAIResponsesErrorDTO: Decodable, Sendable, Equatable {
    public let code: String?
    public let message: String?
}
