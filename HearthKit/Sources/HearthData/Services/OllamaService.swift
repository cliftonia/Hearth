import Foundation

/// Talks to an Ollama server: lists its models and runs chats.
public struct OllamaService: Sendable {
    private let session: URLSession

    public init(session: URLSession = .hearth) {
        self.session = session
    }

    /// Every model the server has, whether or not it can hold a conversation.
    public func fetchModels(baseURL: URL) async throws -> [OllamaModelDTO] {
        var request = URLRequest(url: baseURL.appending(path: "api/tags"))
        request.timeoutInterval = 15
        return try await session.decoded(OllamaTagsDTO.self, for: request).models
    }

    /// What one model was built with: how much it can read at once, and whether its settings fix a context size.
    public func showModel(baseURL: URL, name: String) async throws -> OllamaModelShowDTO {
        var request = try URLRequest.jsonPost(url: baseURL.appending(path: "api/show"), body: OllamaShowRequestDTO(model: name))
        request.timeoutInterval = 15
        return try await session.decoded(OllamaModelShowDTO.self, for: request)
    }

    /// The vectors the given model makes of the texts, one for each and in their order, for comparing what texts
    /// mean. A server that answers with another number of vectors than it was sent texts has not answered.
    public func embed(baseURL: URL, model: String, input: [String]) async throws -> [[Float]] {
        let body = OllamaEmbedRequestDTO(model: model, input: input)
        var request = try URLRequest.jsonPost(url: baseURL.appending(path: "api/embed"), body: body)
        request.timeoutInterval = 60
        let embeddings = try await session.decoded(OllamaEmbedResponseDTO.self, for: request).embeddings
        guard embeddings.count == input.count else {
            throw HTTPError.invalidResponse
        }
        return embeddings
    }

    /// Asks the server to let go of every model it has loaded, so its memory is free for other work.
    /// A model that was unloaded is loaded again the next time it is spoken to.
    public func unloadModels(baseURL: URL) async throws {
        var request = URLRequest(url: baseURL.appending(path: "api/ps"))
        request.timeoutInterval = 15
        for model in try await session.decoded(OllamaLoadedModelsDTO.self, for: request).models {
            var unload = try URLRequest.jsonPost(url: baseURL.appending(path: "api/generate"), body: OllamaUnloadRequestDTO(model: model.name))
            unload.timeoutInterval = 30
            _ = try await session.validatedData(for: unload)
        }
    }

    /// A single, non-streamed reply.
    public func chat(baseURL: URL, request: OllamaChatRequestDTO) async throws -> OllamaChatChunkDTO {
        let urlRequest = try URLRequest.jsonPost(url: baseURL.appending(path: "api/chat"), body: request)
        let chunk = try await session.decoded(OllamaChatChunkDTO.self, for: urlRequest)
        if let message = chunk.error {
            throw HTTPError.server(message: message)
        }
        return chunk
    }

    /// The reply as it is written, one chunk per streamed line.
    public func streamChat(baseURL: URL, request: OllamaChatRequestDTO) -> AsyncThrowingStream<OllamaChatChunkDTO, any Error> {
        let session = session
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let urlRequest = try URLRequest.jsonPost(url: baseURL.appending(path: "api/chat"), body: request)
                    let (bytes, response) = try await session.bytes(for: urlRequest)
                    guard let http = response as? HTTPURLResponse else {
                        throw HTTPError.invalidResponse
                    }
                    for try await line in bytes.lines where !line.isEmpty {
                        guard (200..<300).contains(http.statusCode) else {
                            throw Self.failure(statusCode: http.statusCode, line: line)
                        }
                        let chunk = try OllamaChatChunkDTO(line: line)
                        if let message = chunk.error {
                            throw HTTPError.server(message: message)
                        }
                        continuation.yield(chunk)
                    }
                    guard (200..<300).contains(http.statusCode) else {
                        throw HTTPError.status(code: http.statusCode, body: "")
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// The error for a line of a failed response: the server's own message when the line carries one, otherwise the status.
    private static func failure(statusCode: Int, line: String) -> HTTPError {
        if let message = (try? OllamaChatChunkDTO(line: line))?.error {
            return .server(message: message)
        }
        return .failedStatus(statusCode, text: line)
    }
}
