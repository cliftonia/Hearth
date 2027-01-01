import Foundation

// What is sent to an Ollama server. What it answers with is in `OllamaResponseDTOs.swift`.

// MARK: - Model details

/// The body of a request to `/api/show`.
struct OllamaShowRequestDTO: Encodable, Sendable {
    let model: String
}

/// The body of a request to `/api/embed`: the texts to turn into vectors, several at once, and the model to do it.
struct OllamaEmbedRequestDTO: Encodable, Sendable {
    let model: String
    let input: [String]
}

// MARK: - Tools

/// One argument a tool accepts, described for the model.
public struct OllamaToolPropertyDTO: Encodable, Sendable, Equatable {
    public let type: String
    public let description: String
    /// The only values the model may give, when the property is a choice.
    public let allowedValues: [String]?

    public init(type: String, description: String, allowedValues: [String]? = nil) {
        self.type = type
        self.description = description
        self.allowedValues = allowedValues
    }

    enum CodingKeys: String, CodingKey {
        case type
        case description
        case allowedValues = "enum"
    }
}

/// The arguments a tool accepts, as a JSON Schema object.
public struct OllamaToolParametersDTO: Encodable, Sendable, Equatable {
    public let type: String
    public let properties: [String: OllamaToolPropertyDTO]
    public let required: [String]
}

/// What a tool is called, what it does and what it takes, as the model is told.
public struct OllamaToolSpecDTO: Encodable, Sendable, Equatable {
    public let name: String
    public let description: String
    public let parameters: OllamaToolParametersDTO
}

/// A tool offered to the model: the web search, or one of the three that keep its memory.
public struct OllamaToolDTO: Encodable, Sendable, Equatable {
    public static let webSearchName = "web_search"
    /// The category a model gives, and the search server takes, for a search of the news.
    public static let newsCategory = "news"

    public let type: String
    public let function: OllamaToolSpecDTO

    public static let saveMemoryName = "save_memory"
    public static let updateMemoryName = "update_memory"
    public static let deleteMemoryName = "delete_memory"

    /// The three tools with which a model keeps what it remembers about the user.
    public static let memory: [OllamaToolDTO] = [
        tool(saveMemoryName, "Remember a lasting fact about the user for future conversations.", ["text": "The fact, as one short sentence"]),
        tool(
            updateMemoryName,
            "Replace a saved memory that has changed or was wrong.",
            ["id": "The id of the memory, such as m3", "text": "The corrected fact"]
        ),
        tool(deleteMemoryName, "Forget a saved memory.", ["id": "The id of the memory, such as m3"])
    ]

    /// A tool whose arguments are all required strings, each given with its description.
    private static func tool(_ name: String, _ description: String, _ properties: [String: String]) -> OllamaToolDTO {
        OllamaToolDTO(
            type: "function",
            function: OllamaToolSpecDTO(
                name: name,
                description: description,
                parameters: OllamaToolParametersDTO(
                    type: "object",
                    properties: properties.mapValues { OllamaToolPropertyDTO(type: "string", description: $0) },
                    required: properties.keys.sorted()
                )
            )
        )
    }

    /// The tool with which a model searches the web, for news if it says so.
    public static let webSearch = OllamaToolDTO(
        type: "function",
        function: OllamaToolSpecDTO(
            name: webSearchName,
            description: "Search the web for current or factual information. The text of the top pages is returned.",
            parameters: OllamaToolParametersDTO(
                type: "object",
                properties: [
                    "query": OllamaToolPropertyDTO(type: "string", description: "What to search for"),
                    "category": OllamaToolPropertyDTO(
                        type: "string",
                        description: "Use news for current events, headlines and anything from the last few days.",
                        allowedValues: ["general", newsCategory]
                    )
                ],
                required: ["query"]
            )
        )
    )
}

// MARK: - Chat request

/// One message of the conversation as it is sent to the model.
public struct OllamaMessageDTO: Encodable, Sendable, Equatable {
    public let role: String
    public let content: String
    public let imagesBase64: [String]?
    /// On an assistant message: the tool calls the model made in that turn.
    public let toolCalls: [OllamaToolCallDTO]?
    /// On a tool message: the tool whose result this is.
    public let toolName: String?

    public init(role: String, content: String, imagesBase64: [String]? = nil, toolCalls: [OllamaToolCallDTO]? = nil, toolName: String? = nil) {
        self.role = role
        self.content = content
        self.imagesBase64 = imagesBase64
        self.toolCalls = toolCalls
        self.toolName = toolName
    }

    enum CodingKeys: String, CodingKey {
        case role
        case content
        case imagesBase64 = "images"
        case toolCalls = "tool_calls"
        case toolName = "tool_name"
    }
}

/// How hard a thinking model should think: on or off, or a named level for models that grade it.
public enum OllamaThinkDTO: Encodable, Sendable, Equatable {
    case enabled(Bool)
    case level(String)

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .enabled(let isEnabled):
            try container.encode(isEnabled)
        case .level(let level):
            try container.encode(level)
        }
    }
}

/// How the server should run the model for one request. Only the context size is ever set.
public struct OllamaOptionsDTO: Encodable, Sendable, Equatable {
    /// How many tokens of conversation the model is given room for.
    public let contextLength: Int

    public init(contextLength: Int) {
        self.contextLength = contextLength
    }

    enum CodingKeys: String, CodingKey {
        case contextLength = "num_ctx"
    }
}

/// The body of a request to `/api/chat`.
public struct OllamaChatRequestDTO: Encodable, Sendable, Equatable {
    public let model: String
    public let messages: [OllamaMessageDTO]
    public let stream: Bool
    /// Left out entirely for models that cannot think; Ollama rejects the field for those.
    public let think: OllamaThinkDTO?
    /// Left out unless the model may call tools in this request.
    public let tools: [OllamaToolDTO]?
    /// Left out to run the model as the server would by itself.
    public let options: OllamaOptionsDTO?

    public init(
        model: String,
        messages: [OllamaMessageDTO],
        stream: Bool,
        think: OllamaThinkDTO?,
        tools: [OllamaToolDTO]? = nil,
        options: OllamaOptionsDTO? = nil
    ) {
        self.model = model
        self.messages = messages
        self.stream = stream
        self.think = think
        self.tools = tools
        self.options = options
    }
}

// MARK: - Unloading

/// A request that loads nothing and keeps nothing: it tells the server to unload the named model at once.
struct OllamaUnloadRequestDTO: Encodable, Sendable {
    let model: String
    let keepAlive = 0

    enum CodingKeys: String, CodingKey {
        case model
        case keepAlive = "keep_alive"
    }
}
