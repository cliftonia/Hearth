import Foundation
import HearthData

/// Who a message sent to the model is from.
public enum PromptRole: String, Sendable {
    case system
    case user
    case assistant
    /// The result of something the model asked for: a web search, or a change to what it remembers.
    case tool
}

/// One message as the model is sent it.
public struct PromptMessage: Sendable, Equatable {
    public let role: PromptRole
    public let text: String
    public let imagesJPEG: [Data]
    /// On an assistant message: the web searches the model asked for in that turn.
    public let searchQueries: [String]
    /// On an assistant message: the memory change the model asked for. On a tool message: the change this is the result of.
    public let memoryRequest: MemoryRequest?

    public init(role: PromptRole, text: String, imagesJPEG: [Data] = [], searchQueries: [String] = [], memoryRequest: MemoryRequest? = nil) {
        self.role = role
        self.text = text
        self.imagesJPEG = imagesJPEG
        self.searchQueries = searchQueries
        self.memoryRequest = memoryRequest
    }
}

/// Everything one call to the model needs: which model, what has been said and what it may ask for.
public struct ChatRequest: Sendable, Equatable {
    public let model: ChatModel
    public let messages: [PromptMessage]
    /// How hard a model that can think should; ignored for models that cannot.
    public let thinking: ThinkingLevelKind
    /// Whether the model may ask for a web search in this request.
    public let isWebSearchOffered: Bool
    /// Whether the model may change what it remembers about the user in this request.
    public let isMemoryOffered: Bool

    public init(
        model: ChatModel,
        messages: [PromptMessage],
        thinking: ThinkingLevelKind = .medium,
        isWebSearchOffered: Bool = false,
        isMemoryOffered: Bool = false
    ) {
        self.model = model
        self.messages = messages
        self.thinking = thinking
        self.isWebSearchOffered = isWebSearchOffered
        self.isMemoryOffered = isMemoryOffered
    }
}

/// One piece of a reply as it streams in.
public enum ChatDelta: Sendable, Equatable {
    case thinking(String)
    case text(String)
    /// The model asked for a web search.
    case searchRequested(SearchRequest)
    /// The model asked to change what it remembers.
    case memoryRequested(MemoryRequest)
    /// The server's figures for the call, given as it ends: how much was written, how fast, and from how much.
    case statistics(ReplyStatistics)
}

/// How the domain reaches whatever a model is run by: the user's chat server, or a cloud provider. The interactors
/// ask it for a turn and do not know which answers; `ChatRouter` chooses by the model.
public struct ChatDataProvider: Sendable {
    /// The models on the given server that can hold a conversation.
    public let fetchModels: @Sendable (URL) async throws -> [ChatModel]
    /// The reply as it is written, piece by piece.
    public let streamChat: @Sendable (URL?, ChatRequest) -> AsyncThrowingStream<ChatDelta, any Error>
    /// The whole text of a reply that is not streamed, for short side requests such as a title.
    public let complete: @Sendable (URL?, ChatRequest) async throws -> String
    /// The most tokens the given model can take in at once; `nil` when it is not known.
    public let contextLimit: @Sendable (URL?, ChatModel) async -> Int?

    /// The address in each is the user's chat server's, and is `nil` when none is set: a model of a cloud
    /// provider's is reached without it.
    public init(
        fetchModels: @escaping @Sendable (URL) async throws -> [ChatModel],
        streamChat: @escaping @Sendable (URL?, ChatRequest) -> AsyncThrowingStream<ChatDelta, any Error>,
        complete: @escaping @Sendable (URL?, ChatRequest) async throws -> String,
        contextLimit: @escaping @Sendable (URL?, ChatModel) async -> Int? = { _, _ in nil }
    ) {
        self.fetchModels = fetchModels
        self.streamChat = streamChat
        self.complete = complete
        self.contextLimit = contextLimit
    }
}

// MARK: - Mapping to and from the server's types

extension OllamaChatRequestDTO {
    /// Thinking and tools are sent only to models that have them. `room` is how many tokens of conversation to ask
    /// the server to make room for; `nil` leaves the server to its own size.
    init(from request: ChatRequest, stream: Bool, room: Int? = nil) {
        self.init(
            model: request.model.id.rawValue,
            messages: request.messages.map(OllamaMessageDTO.init(from:)),
            stream: stream,
            think: request.model.canThink ? OllamaThinkDTO(from: request.thinking) : nil,
            tools: Self.tools(for: request),
            options: room.map(OllamaOptionsDTO.init(contextLength:))
        )
    }

    /// The tools offered in this request; `nil` when there are none or the model cannot call tools.
    private static func tools(for request: ChatRequest) -> [OllamaToolDTO]? {
        guard request.model.canUseTools else {
            return nil
        }
        let tools = (request.isWebSearchOffered ? [OllamaToolDTO.webSearch] : []) + (request.isMemoryOffered ? OllamaToolDTO.memory : [])
        return tools.isEmpty ? nil : tools
    }
}

extension ChatDelta {
    /// The request a tool call stands for; `nil` for a call the app does not know or that lacks what it needs.
    init?(from call: OllamaToolCallDTO) {
        let arguments = call.function.arguments
        let text = arguments.text.flatMap { $0.isEmpty ? nil : $0 }
        let id = arguments.id.flatMap { $0.isEmpty ? nil : Memory.ID($0) }
        switch call.function.name {
        case OllamaToolDTO.webSearchName:
            guard let query = arguments.query, !query.isEmpty else {
                return nil
            }
            let isNews = arguments.category == OllamaToolDTO.newsCategory
            self = .searchRequested(SearchRequest(query: query, kind: isNews ? .news : .general))
        case OllamaToolDTO.saveMemoryName:
            guard let text else {
                return nil
            }
            self = .memoryRequested(.save(text))
        case OllamaToolDTO.updateMemoryName:
            guard let id, let text else {
                return nil
            }
            self = .memoryRequested(.update(id, text))
        case OllamaToolDTO.deleteMemoryName:
            guard let id else {
                return nil
            }
            self = .memoryRequested(.delete(id))
        // swiftlint:disable:next no_default_case - the switch is over a tool's name, which is text
        default:
            return nil
        }
    }
}

extension OllamaToolCallDTO {
    /// The tool call that stands for a memory change, for showing the model what it asked for.
    init(from request: MemoryRequest) {
        switch request {
        case .save(let text):
            self.init(function: OllamaToolFunctionDTO(name: OllamaToolDTO.saveMemoryName, arguments: OllamaToolArgumentsDTO(text: text)))
        case .update(let id, let text):
            self.init(function: OllamaToolFunctionDTO(name: OllamaToolDTO.updateMemoryName, arguments: OllamaToolArgumentsDTO(text: text, id: id.rawValue)))
        case .delete(let id):
            self.init(function: OllamaToolFunctionDTO(name: OllamaToolDTO.deleteMemoryName, arguments: OllamaToolArgumentsDTO(id: id.rawValue)))
        }
    }
}

extension OllamaMessageDTO {
    /// An assistant message carries the tool calls made in it; a tool message names the tool it answers instead.
    init(from message: PromptMessage) {
        let isToolResult = message.role == .tool
        let searches = message.searchQueries.map { query in
            OllamaToolCallDTO(function: OllamaToolFunctionDTO(name: OllamaToolDTO.webSearchName, arguments: OllamaToolArgumentsDTO(query: query)))
        }
        let memoryCall = message.memoryRequest.map(OllamaToolCallDTO.init(from:))
        let calls = isToolResult ? [] : searches + (memoryCall.map { [$0] } ?? [])
        self.init(
            role: message.role.rawValue,
            content: message.text,
            imagesBase64: message.imagesJPEG.isEmpty ? nil : message.imagesJPEG.map { $0.base64EncodedString() },
            toolCalls: calls.isEmpty ? nil : calls,
            toolName: isToolResult ? (memoryCall?.function.name ?? OllamaToolDTO.webSearchName) : nil
        )
    }
}

extension OllamaThinkDTO {
    /// Off is sent as a plain `false`; every other level by its name.
    init(from level: ThinkingLevelKind) {
        switch level {
        case .off:
            self = .enabled(false)
        case .low, .medium, .high:
            self = .level(level.rawValue)
        }
    }
}
