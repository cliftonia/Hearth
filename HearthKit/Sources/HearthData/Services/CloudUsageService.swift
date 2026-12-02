import Foundation

/// Asks the cloud service that hosts cloud models how much of the account's plan has been used.
///
/// These questions go to the service itself, not through the user's own server, and only with the key the user gave
/// for the purpose. The key goes only into the `Authorization` header; nothing here logs a request.
public struct CloudUsageService: Sendable {
    /// Where the service's account questions are answered.
    public static let baseURL = URL(string: "https://ollama.com")

    /// The service answers at once or not at all; nothing here waits on a model.
    private static let timeoutSeconds: TimeInterval = 20

    private let session: URLSession
    private let baseURL: URL?

    /// - Parameter session: One that keeps no cookies and no cache, as nothing the service says is kept on disk.
    public init(session: URLSession = .hearthSync, baseURL: URL? = CloudUsageService.baseURL) {
        self.session = session
        self.baseURL = baseURL
    }

    /// `GET /api/balance`: what is left of the plan's allowance and of any credit bought.
    public func balance(key: String) async throws -> CloudBalanceDTO {
        try await get("api/balance", key: key)
    }

    /// `GET /api/usage?range=7d`: what was asked of the service over the last seven days.
    public func weekUsage(key: String) async throws -> CloudUsageDTO {
        try await get("api/usage", key: key, query: [URLQueryItem(name: "range", value: "7d")])
    }

    /// The answer read as the given shape. A failure status is thrown, and so is an answer of another shape.
    private func get<Value: Decodable>(_ path: String, key: String, query: [URLQueryItem] = []) async throws -> Value {
        guard let baseURL else {
            throw HTTPError.invalidResponse
        }
        var url = baseURL.appending(path: path)
        if !query.isEmpty {
            url.append(queryItems: query)
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = Self.timeoutSeconds
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return try await session.decoded(Value.self, for: request)
    }
}
