import Foundation

// What an Ollama server answers with. What is sent to it is in `OllamaRequestDTOs.swift`.

// MARK: - Model list

/// The answer to `/api/tags`: every model the server has.
public struct OllamaTagsDTO: Decodable, Sendable {
    public let models: [OllamaModelDTO]
}

/// The answer to `/api/embed`: one vector for each text sent, in the order they were sent.
struct OllamaEmbedResponseDTO: Decodable, Sendable {
    let embeddings: [[Float]]
}

/// The finer details of a model; only its size is read.
public struct OllamaModelDetailsDTO: Decodable, Sendable {
    public let parameterSize: String?

    enum CodingKeys: String, CodingKey {
        case parameterSize = "parameter_size"
    }
}

/// One model as the server lists it.
public struct OllamaModelDTO: Decodable, Sendable {
    public let name: String
    /// Present when the model runs on a remote host rather than on the server itself.
    public let remoteHost: String?
    public let details: OllamaModelDetailsDTO?
    /// What the model can do, such as `completion`, `vision` or `tools`; `nil` when the server does not say.
    public let capabilities: [String]?

    enum CodingKeys: String, CodingKey {
        case name
        case remoteHost = "remote_host"
        case details
        case capabilities
    }
}

/// The answer to `/api/show`: what one model was built with. Only what bears on how much it can read at once is kept.
public struct OllamaModelShowDTO: Decodable, Sendable, Equatable {
    /// The most tokens the model itself can take in, as its file records it; `nil` when the server does not say.
    public let contextLength: Int?
    /// The context size the model's own settings fix on the server, when whoever made it chose one.
    public let fixedContextLength: Int?

    public init(contextLength: Int?, fixedContextLength: Int?) {
        self.contextLength = contextLength
        self.fixedContextLength = fixedContextLength
    }

    private struct Key: CodingKey {
        let stringValue: String
        let intValue: Int? = nil

        init(_ name: String) {
            stringValue = name
        }

        init?(stringValue: String) {
            self.stringValue = stringValue
        }

        init?(intValue: Int) {
            nil
        }
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: Key.self)
        // The model's details are keyed by its family, as in `gemma3.context_length`, among values of every kind.
        let details = try? container.nestedContainer(keyedBy: Key.self, forKey: Key("model_info"))
        contextLength = details?.allKeys
            .first { $0.stringValue.hasSuffix(".context_length") }
            .flatMap { try? details?.decode(Int.self, forKey: $0) }
        // The settings come as lines of text, a name and a value on each: `num_ctx    8192`.
        let settings = (try? container.decodeIfPresent(String.self, forKey: Key("parameters"))) ?? ""
        fixedContextLength = settings.split(whereSeparator: \.isNewline)
            .map { $0.split(whereSeparator: \.isWhitespace) }
            .first { $0.first == "num_ctx" }
            .flatMap { $0.last.flatMap { Int($0) } }
    }
}

// MARK: - Tool calls

/// What a model passed when it called a tool. Each tool fills in only the fields it uses.
public struct OllamaToolArgumentsDTO: Codable, Sendable, Equatable {
    /// What to search the web for, for the web search tool.
    public let query: String?
    /// "news" when the model wants current events rather than the general web.
    public let category: String?
    /// The fact to remember, for the memory tools.
    public let text: String?
    /// Which saved memory to change or forget, for the memory tools.
    public let id: String?

    public init(query: String? = nil, category: String? = nil, text: String? = nil, id: String? = nil) {
        self.query = query
        self.category = category
        self.text = text
        self.id = id
    }

    /// Reads each field for what it can. A model may pass a number where words were asked for, or a list where one
    /// value was: a field of the wrong shape is read as absent, so that one bad argument does not end the whole
    /// reply. An `id` given as a whole number is taken as its digits.
    public init(from decoder: any Decoder) throws {
        let container = try? decoder.container(keyedBy: CodingKeys.self)
        query = try? container?.decode(String.self, forKey: .query)
        category = try? container?.decode(String.self, forKey: .category)
        text = try? container?.decode(String.self, forKey: .text)
        if let number = try? container?.decode(Int.self, forKey: .id) {
            id = String(number)
        } else {
            id = try? container?.decode(String.self, forKey: .id)
        }
    }
}

/// The tool a model called, by name, with what it passed.
public struct OllamaToolFunctionDTO: Codable, Sendable, Equatable {
    public let name: String
    public let arguments: OllamaToolArgumentsDTO

    public init(name: String, arguments: OllamaToolArgumentsDTO) {
        self.name = name
        self.arguments = arguments
    }
}

/// One tool call made by a model, in the wrapping Ollama gives it.
public struct OllamaToolCallDTO: Codable, Sendable, Equatable {
    public let function: OllamaToolFunctionDTO

    public init(function: OllamaToolFunctionDTO) {
        self.function = function
    }
}

// MARK: - Chat reply

/// What one piece of a reply carries: text, thinking, tool calls, or any mix of them.
public struct OllamaChunkMessageDTO: Decodable, Sendable, Equatable {
    public let content: String?
    public let thinking: String?
    public let toolCalls: [OllamaToolCallDTO]?

    enum CodingKeys: String, CodingKey {
        case content
        case thinking
        case toolCalls = "tool_calls"
    }
}

/// One piece of a reply from `/api/chat`: a streamed line, or the whole of a reply that was not streamed.
public struct OllamaChatChunkDTO: Decodable, Sendable, Equatable {
    public let message: OllamaChunkMessageDTO?
    public let done: Bool?
    /// Set when the server reports a failure in place of a reply.
    public let error: String?
    /// On the last piece of a reply: how many tokens the model wrote. `nil` on every other piece, and from a
    /// server or model that does not say.
    public let evalCount: Int?
    /// On the last piece: how long the model took to write them, in nanoseconds.
    public let evalDurationNanoseconds: Int?
    /// On the last piece: how many tokens the model was given to read.
    public let promptEvalCount: Int?

    enum CodingKeys: String, CodingKey {
        case message
        case done
        case error
        case evalCount = "eval_count"
        case evalDurationNanoseconds = "eval_duration"
        case promptEvalCount = "prompt_eval_count"
    }

    /// Decodes one line of the newline-delimited JSON that `/api/chat` streams.
    public init(line: String) throws {
        self = try JSONDecoder().decode(OllamaChatChunkDTO.self, from: Data(line.utf8))
    }
}

// MARK: - Loaded models

/// The models the server has in memory right now.
struct OllamaLoadedModelsDTO: Decodable, Sendable {
    struct Model: Decodable, Sendable {
        let name: String
    }

    let models: [Model]
}
