import Foundation
import HearthData

/// One way of reaching models: the user's own chat server, a service that speaks the OpenAI chat format, or
/// Anthropic's API. Each speaks its own wire format and answers in the app's own terms, so that nothing above it
/// knows which it is talking to.
public struct ChatTransport: Sendable {
    /// The models at the endpoint that can hold a conversation.
    public let fetchModels: @Sendable (ChatEndpoint) async throws -> [ChatModel]
    /// The reply as it is written, piece by piece. Stopping the stream stops the request.
    public let streamChat: @Sendable (ChatEndpoint, ChatRequest) -> AsyncThrowingStream<ChatDelta, any Error>
    /// The whole text of a reply, for short side requests such as a title.
    public let complete: @Sendable (ChatEndpoint, ChatRequest) async throws -> String
    /// The most tokens the model can take in at once; `nil` when it is not known.
    public let contextLimit: @Sendable (ChatEndpoint, ChatModel) async -> Int?

    public init(
        fetchModels: @escaping @Sendable (ChatEndpoint) async throws -> [ChatModel],
        streamChat: @escaping @Sendable (ChatEndpoint, ChatRequest) -> AsyncThrowingStream<ChatDelta, any Error>,
        complete: @escaping @Sendable (ChatEndpoint, ChatRequest) async throws -> String,
        contextLimit: @escaping @Sendable (ChatEndpoint, ChatModel) async -> Int? = { _, _ in nil }
    ) {
        self.fetchModels = fetchModels
        self.streamChat = streamChat
        self.complete = complete
        self.contextLimit = contextLimit
    }
}

extension ChatTransport {
    /// The whole text of a streamed reply, without its thinking: how a transport that only streams answers a side
    /// request.
    static func text(of stream: AsyncThrowingStream<ChatDelta, any Error>) async throws -> String {
        var text = ""
        for try await delta in stream {
            if case .text(let piece) = delta {
                text += piece
            }
        }
        return text
    }

    /// A cloud provider's reply as it is written, ended with the provider's token counts and the app's own measure
    /// of the time, from the request being sent to the reply ending. A failure is given its meaning for a cloud
    /// provider. Stopping the stream stops the request.
    ///
    /// - Parameter read: Reads the provider's stream, handing on each piece, and returns its token counts, or
    ///   `nil` when it gave none.
    static func timedReply(
        now: @escaping @Sendable () -> Date,
        read: @escaping @Sendable (_ yield: (ChatDelta) -> Void) async throws -> (prompt: Int?, output: Int?)?
    ) -> AsyncThrowingStream<ChatDelta, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let startedAt = now()
                    if let tokens = try await read({ continuation.yield($0) }) {
                        let seconds = now().timeIntervalSince(startedAt)
                        continuation.yield(.statistics(ReplyStatistics(outputTokens: tokens.output, generationSeconds: seconds, promptTokens: tokens.prompt)))
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: ChatError.cloudRemapping(error))
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// A stream that fails at once, for a request that cannot be sent anywhere.
    static func failing(_ error: any Error) -> AsyncThrowingStream<ChatDelta, any Error> {
        AsyncThrowingStream { $0.finish(throwing: error) }
    }
}

/// Chooses the transport a request goes by, from where its model is found.
public struct ChatRouter: Sendable {
    /// The user's own chat server.
    public let server: ChatTransport
    public let cloud: @Sendable (CloudProviderKind) -> ChatTransport
    /// Where a provider is reached and the key it asks for. Throws when the provider is not set up.
    public let endpoint: @Sendable (CloudProviderKind) throws -> ChatEndpoint
    /// Whether the user has agreed to have chats sent to a recipient that is not their own server.
    public let isAllowed: @Sendable (CloudRecipientKind) -> Bool

    public init(
        server: ChatTransport,
        cloud: @escaping @Sendable (CloudProviderKind) -> ChatTransport,
        endpoint: @escaping @Sendable (CloudProviderKind) throws -> ChatEndpoint,
        isAllowed: @escaping @Sendable (CloudRecipientKind) -> Bool
    ) {
        self.server = server
        self.cloud = cloud
        self.endpoint = endpoint
        self.isAllowed = isAllowed
    }

    /// The transport for the model and where it is to reach. `serverURL` is the user's chat server's address, which
    /// only a model of the server's needs. A model of a provider this app does not know has nowhere to go, and one
    /// whose recipient the user has not agreed to goes nowhere either (`ChatError.consentNeeded`).
    public func route(for model: ChatModel, serverURL: URL?) throws -> (transport: ChatTransport, endpoint: ChatEndpoint) {
        if let recipient = CloudRecipientKind(of: model), !isAllowed(recipient) {
            throw ChatError.consentNeeded
        }
        switch ModelAddress(id: model.id).source {
        case .server:
            guard let serverURL else {
                throw ChatError.serverNotConfigured
            }
            return (server, ChatEndpoint(baseURL: serverURL))
        case .provider(let provider):
            return (cloud(provider), try endpoint(provider))
        case .unknownProvider:
            throw ChatError.noModelSelected
        }
    }
}

public extension ChatDataProvider {
    /// Sends each request by the transport the router chooses for its model.
    static func routed(by router: ChatRouter) -> ChatDataProvider {
        ChatDataProvider(
            fetchModels: { serverURL in
                try await router.server.fetchModels(ChatEndpoint(baseURL: serverURL))
            },
            streamChat: { serverURL, request in
                do {
                    let route = try router.route(for: request.model, serverURL: serverURL)
                    return route.transport.streamChat(route.endpoint, request)
                } catch {
                    return ChatTransport.failing(error)
                }
            },
            complete: { serverURL, request in
                let route = try router.route(for: request.model, serverURL: serverURL)
                return try await route.transport.complete(route.endpoint, request)
            },
            contextLimit: { serverURL, model in
                guard let route = try? router.route(for: model, serverURL: serverURL) else {
                    return nil
                }
                return await route.transport.contextLimit(route.endpoint, model)
            }
        )
    }

    /// The user's Ollama server for its own models, and the cloud providers for theirs.
    static func live(service: OllamaService = OllamaService(), cloud: CloudProviderDataProvider = .live()) -> ChatDataProvider {
        .routed(by: ChatRouter(
            server: .ollama(service: service),
            cloud: cloud.transport,
            endpoint: { try cloud.endpoint(for: $0) },
            isAllowed: cloud.consent.isGiven
        ))
    }
}

public extension ServerSettings {
    /// The chat server's address for a request to the given model. A model of the server's cannot be reached
    /// without one, which is thrown as `ChatError.serverNotConfigured`; a cloud provider's model needs none.
    func chatURL(for model: ChatModel) throws -> URL? {
        if ollamaURL == nil, model.isOnServer {
            throw ChatError.serverNotConfigured
        }
        return ollamaURL
    }
}
