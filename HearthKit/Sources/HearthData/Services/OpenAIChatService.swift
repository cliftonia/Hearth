import Foundation
import HearthCore

/// Talks to a service that speaks the OpenAI chat completions format, at whatever address it is given.
///
/// The key goes in the `Authorization` header and nowhere else, and only to the address in the endpoint.
public struct OpenAIChatService: Sendable {
    private let session: URLSession

    public init(session: URLSession = .hearthCloud) {
        self.session = session
    }

    /// Every model the service lists.
    public func fetchModels(endpoint: ChatEndpoint) async throws -> [OpenAIModelDTO] {
        let data = try await session.cloudData(for: try Self.modelsRequest(endpoint: endpoint), key: endpoint.key)
        return try JSONDecoder().decode(OpenAIModelListDTO.self, from: data).data
    }

    /// The reply as it is written. A failure the service reports in the middle of it is thrown.
    public func streamChat(endpoint: ChatEndpoint, request body: OpenAIChatRequestDTO) -> AsyncThrowingStream<OpenAIChatChunkDTO, any Error> {
        session.cloudEvents(
            OpenAIChatChunkDTO.self,
            key: endpoint.key,
            request: { try Self.chatRequest(endpoint: endpoint, body: body) },
            check: { chunk in
                if let error = chunk.error {
                    throw HTTPError.cloudFailure(message: error.message, code: error.code, key: endpoint.key)
                }
            }
        )
    }

    /// The reply as OpenAI's own Responses API writes it. A failure reported in the middle of it is thrown.
    public func streamResponse(
        endpoint: ChatEndpoint,
        request body: OpenAIResponsesRequestDTO
    ) -> AsyncThrowingStream<OpenAIResponsesEventDTO, any Error> {
        session.cloudEvents(
            OpenAIResponsesEventDTO.self,
            key: endpoint.key,
            request: { try Self.responsesRequest(endpoint: endpoint, body: body) },
            check: { event in
                if event.type == "error" || event.type == "response.failed" {
                    let error = event.error ?? event.response?.error
                    throw HTTPError.cloudFailure(message: error?.message, code: Self.status(of: error?.code), key: endpoint.key)
                }
            }
        )
    }

    static func modelsRequest(endpoint: ChatEndpoint) throws -> URLRequest {
        try endpoint.request(path: "models", headers: headers(for: endpoint))
    }

    static func chatRequest(endpoint: ChatEndpoint, body: OpenAIChatRequestDTO) throws -> URLRequest {
        try endpoint.request(path: "chat/completions", headers: headers(for: endpoint), body: try JSONEncoder().encode(body))
    }

    static func responsesRequest(endpoint: ChatEndpoint, body: OpenAIResponsesRequestDTO) throws -> URLRequest {
        try endpoint.request(path: "responses", headers: headers(for: endpoint), body: try JSONEncoder().encode(body))
    }

    /// The status a failure named inside a stream stands for; `nil` for one that only its message explains.
    private static func status(of code: String?) -> Int? {
        guard let code else {
            return nil
        }
        return HTTPError.saysOutOfCredit([code]) ? 402 : ["rate_limit_exceeded": 429, "slow_down": 429, "server_error": 500][code]
    }

    /// A service the user runs themselves may ask for no key, and is then sent none.
    private static func headers(for endpoint: ChatEndpoint) -> [String: String] {
        endpoint.key.map { ["Authorization": "Bearer \($0.revealed)"] } ?? [:]
    }
}
