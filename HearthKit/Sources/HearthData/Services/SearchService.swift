import Foundation

/// The answer SearXNG gives to a search.
public struct SearchResponseDTO: Decodable, Sendable {
    public let results: [SearchResultDTO]
}

/// One search result. Any part of it may be missing.
public struct SearchResultDTO: Decodable, Sendable, Equatable {
    public let title: String?
    public let url: String?
    public let content: String?
    /// When it was published, as a date and time in ISO 8601 without a zone; few results but the news have one.
    public let publishedDate: String?

    public init(title: String?, url: String?, content: String?, publishedDate: String? = nil) {
        self.title = title
        self.url = url
        self.content = content
        self.publishedDate = publishedDate
    }
}

/// Queries a SearXNG instance through its JSON format.
public struct SearchService: Sendable {
    private let session: URLSession

    public init(session: URLSession = .hearth) {
        self.session = session
    }

    /// - Parameters:
    ///   - category: A SearXNG category such as `news`; `nil` searches the general web.
    ///   - timeRange: How far back to look, such as `week`; `nil` for any time.
    public func search(baseURL: URL, query: String, category: String? = nil, timeRange: String? = nil) async throws -> [SearchResultDTO] {
        var items = [URLQueryItem(name: "q", value: query), URLQueryItem(name: "format", value: "json")]
        if let category {
            items.append(URLQueryItem(name: "categories", value: category))
        }
        if let timeRange {
            items.append(URLQueryItem(name: "time_range", value: timeRange))
        }
        let url = baseURL.appending(path: "search").appending(queryItems: items)
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        return try await session.decoded(SearchResponseDTO.self, for: request).results
    }
}
