import Foundation
import HearthData

/// Which part of the web a search covers.
public enum SearchKind: Sendable, Equatable {
    case general
    /// Current events and headlines.
    case news
}

/// A web search a model asked for.
public struct SearchRequest: Sendable, Equatable {
    public let query: String
    public let kind: SearchKind

    public init(query: String, kind: SearchKind = .general) {
        self.query = query
        self.kind = kind
    }
}

/// How the domain searches the web and reads the pages it finds.
public struct SearchDataProvider: Sendable {
    /// The raw HTML of a page, for reading what a result actually says.
    public let fetchPage: @Sendable (URL) async throws -> String
    /// The results of a search made on the given search server.
    public let search: @Sendable (URL, SearchRequest) async throws -> [SearchSource]

    public init(
        fetchPage: @escaping @Sendable (URL) async throws -> String = { _ in "" },
        search: @escaping @Sendable (URL, SearchRequest) async throws -> [SearchSource]
    ) {
        self.fetchPage = fetchPage
        self.search = search
    }
}

public extension SearchDataProvider {
    /// Backed by a SearXNG server, with pages fetched by the phone itself.
    static func live(
        service: SearchService = SearchService(),
        pages: PageService = PageService(),
        now: @escaping @Sendable () -> Date = { Date() }
    ) -> SearchDataProvider {
        SearchDataProvider(
            fetchPage: { url in try await pages.fetchHTML(url: url) },
            search: { baseURL, request in
                let results = switch request.kind {
                case .general:
                    try await service.search(baseURL: baseURL, query: request.query)
                case .news:
                    try await news(for: request.query, now: now()) { category, timeRange in
                        try await service.search(baseURL: baseURL, query: request.query, category: category, timeRange: timeRange)
                    }
                }
                return results.compactMap(SearchSource.init(from:))
            }
        )
    }
}

extension SearchDataProvider {
    /// The news on a subject. A search server's news engines are often out of order, and then answer with stories
    /// years old, so the general web is asked as well for what is new this week, and the two are taken in turn.
    /// The web at any time is asked only when neither found anything. One that fails is done
    /// without; where both do, that last search says what is wrong.
    ///
    /// - Parameter search: Searches a category, `nil` for the general web, over a range of time.
    static func news(
        for query: String,
        now: Date,
        search: @escaping @Sendable (_ category: String?, _ timeRange: String?) async throws -> [SearchResultDTO]
    ) async throws -> [SearchResultDTO] {
        async let stories = search(OllamaToolDTO.newsCategory, nil)
        async let pages = search(nil, "week")
        let fresh = try? await NewsSelector(query: query, now: now).fresh(stories)
        let recent = try? await pages
        let found = NewsSelector.alternating(fresh ?? [], recent ?? [])
        return found.isEmpty ? try await search(nil, nil) : found
    }
}

extension SearchSource {
    /// Fails for results whose link is missing or is not a web page.
    init?(from dto: SearchResultDTO) {
        guard let address = dto.url, let url = URL(string: address), Self.isWebLink(url) else {
            return nil
        }
        self.init(title: dto.title ?? address, url: url, snippet: dto.content ?? "")
    }
}
