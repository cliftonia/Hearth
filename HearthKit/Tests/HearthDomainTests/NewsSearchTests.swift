import Foundation
import HearthData
@testable import HearthDomain
import Testing

/// A question about the news is answered with what is new.
struct NewsSearchTests {
    private struct Refused: Error {}

    /// 2 January 2027.
    private static let now = Date(timeIntervalSince1970: 1_798_848_000)

    private static func story(_ title: String, _ published: String? = nil) -> SearchResultDTO {
        SearchResultDTO(title: title, url: "https://news.example/\(title.count)-\(title.prefix(3))", content: nil, publishedDate: published)
    }

    private static let old = story("SpaceX launches its first crew", "2024-12-19T03:07:29")
    private static let new = story("SpaceX plans a moon network", "2026-12-30T02:41:32")
    private static let other = story("Car prices will go up", "2026-12-30T15:16:06")
    private static let page = story("SpaceX launch schedule")

    @Test func `old stories, undated ones and those about something else are left out`() {
        let subject = NewsSelector(query: "latest SpaceX news", now: Self.now)

        #expect(subject.fresh([Self.old, Self.new, Self.other, Self.page]) == [Self.new])
    }

    @Test func `a question with no subject of its own takes every recent story`() {
        #expect(NewsSelector(query: "What's the latest news today?", now: Self.now).fresh([Self.old, Self.new, Self.other]) == [Self.new, Self.other])
    }

    @Test func `news and this week's pages are taken in turn, each address once`() {
        #expect(NewsSelector.alternating([Self.new], [Self.page, Self.new, Self.other]) == [Self.new, Self.page, Self.other])
    }

    @Test func `the news and the week's web are both asked`() async throws {
        let found = try await SearchDataProvider.news(for: "SpaceX", now: Self.now) { category, timeRange in
            guard category == nil else {
                return [Self.old, Self.new]
            }
            return [Self.page].filter { _ in timeRange == "week" }
        }
        #expect(found == [Self.new, Self.page])
    }

    @Test func `one search that fails is done without`() async throws {
        let withoutNews = try await SearchDataProvider.news(for: "SpaceX", now: Self.now) { category, _ in
            guard category == nil else {
                throw Refused()
            }
            return [Self.page]
        }
        #expect(withoutNews == [Self.page])
        let withoutPages = try await SearchDataProvider.news(for: "SpaceX", now: Self.now) { category, _ in
            guard category != nil else {
                throw Refused()
            }
            return [Self.new]
        }
        #expect(withoutPages == [Self.new])
    }

    @Test func `with nothing new, the web at any time is asked, and its failure is told`() async throws {
        let found = try await SearchDataProvider.news(for: "SpaceX", now: Self.now) { category, timeRange in
            [Self.page].filter { _ in category == nil && timeRange == nil }
        }
        #expect(found == [Self.page])
        await #expect(throws: Refused.self) {
            _ = try await SearchDataProvider.news(for: "SpaceX", now: Self.now) { _, _ in throw Refused() }
        }
    }
}
