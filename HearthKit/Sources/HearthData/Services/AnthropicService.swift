import Foundation
import HearthCore

/// Talks to Anthropic's Messages API.
///
/// The key goes in the `x-api-key` header and nowhere else, and only to the address in the endpoint.
public struct AnthropicService: Sendable {
    /// The version of the API the requests are written for, which the API requires to be named.
    static let version = "2026-10-21"
    /// How many models are asked for at once, and how many times at most: far more than there are.
    private static let pageSize = 1000
    private static let maximumPages = 5

    private let session: URLSession

    public init(session: URLSession = .hearthCloud) {
        self.session = session
    }

    /// Every model the key can use.
    public func fetchModels(endpoint: ChatEndpoint) async throws -> [AnthropicModelDTO] {
        var models: [AnthropicModelDTO] = []
        var after: String?
        for _ in 0..<Self.maximumPages {
            let data = try await session.cloudData(for: try Self.modelsRequest(endpoint: endpoint, after: after), key: endpoint.key)
            let page = try JSONDecoder().decode(AnthropicModelListDTO.self, from: data)
            models += page.data
            guard page.hasMore == true, let last = page.lastID else {
                break
            }
            after = last
        }
        return models
    }

    /// The reply as it is written. A failure the API reports in the middle of it is thrown.
    public func streamMessages(
        endpoint: ChatEndpoint,
        request body: AnthropicMessagesRequestDTO
    ) -> AsyncThrowingStream<AnthropicStreamEventDTO, any Error> {
        session.cloudEvents(
            AnthropicStreamEventDTO.self,
            key: endpoint.key,
            request: { try Self.messagesRequest(endpoint: endpoint, body: body) },
            check: { event in
                if event.type == "error" {
                    throw HTTPError.cloudFailure(message: event.error?.message, code: Self.status(of: event.error?.type), key: endpoint.key)
                }
            }
        )
    }

    static func modelsRequest(endpoint: ChatEndpoint, after: String? = nil) throws -> URLRequest {
        let query = [URLQueryItem(name: "limit", value: String(pageSize))] + (after.map { [URLQueryItem(name: "after_id", value: $0)] } ?? [])
        return try endpoint.request(path: "v1/models", query: query, headers: headers(for: endpoint))
    }

    static func messagesRequest(endpoint: ChatEndpoint, body: AnthropicMessagesRequestDTO) throws -> URLRequest {
        try endpoint.request(path: "v1/messages", headers: headers(for: endpoint), body: try JSONEncoder().encode(body))
    }

    private static func headers(for endpoint: ChatEndpoint) -> [String: String] {
        var headers = ["anthropic-version": version]
        if let key = endpoint.key {
            headers["x-api-key"] = key.revealed
        }
        return headers
    }

    /// The status a failure named inside a stream stands for, as the API's own list of errors pairs them.
    private static func status(of kind: String?) -> Int? {
        let statuses = [
            "authentication_error": 401, "billing_error": 402, "permission_error": 403, "not_found_error": 404,
            "rate_limit_error": 429, "api_error": 500, "timeout_error": 504, "overloaded_error": 529
        ]
        return kind.flatMap { statuses[$0] }
    }
}
