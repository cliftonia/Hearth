import Foundation
import HearthData

/// Keeps, of what a search server's news engines give, only what is new and on the subject asked about.
struct NewsSelector {
    /// How old a story may be.
    private static let maximumAgeSeconds: TimeInterval = 14 * 24 * 60 * 60
    /// Words of a question that say it is about the news, not what about.
    private static let commonWords: Set<String> = [
        "news", "latest", "today", "todays", "headline", "headlines", "breaking", "recent", "current", "biggest", "this", "week",
        "the", "and", "for", "are", "what", "happening", "about", "with", "from", "update", "updates", "story", "stories", "events", "right", "now"
    ]

    private let words: Set<String>
    private let oldest: Date

    init(query: String, now: Date) {
        words = Self.words(in: query).subtracting(Self.commonWords)
        oldest = now.addingTimeInterval(-Self.maximumAgeSeconds)
    }

    /// The stories that say when they were published, and were lately, and share a word with the question. A question
    /// with no subject of its own, such as "latest news", takes every recent story.
    func fresh(_ stories: [SearchResultDTO]) -> [SearchResultDTO] {
        stories.filter { story in
            guard let published = story.publishedDate.flatMap(Self.date(from:)), published >= oldest else {
                return false
            }
            return words.isEmpty || !words.isDisjoint(with: Self.words(in: "\(story.title ?? "") \(story.content ?? "")"))
        }
    }

    /// One from each list in turn, then what is left of the longer, each address once.
    static func alternating(_ first: [SearchResultDTO], _ second: [SearchResultDTO]) -> [SearchResultDTO] {
        var known: Set<String> = []
        return (0..<max(first.count, second.count))
            .flatMap { index in [first, second].compactMap { $0.indices.contains(index) ? $0[index] : nil } }
            .filter { result in result.url.map { known.insert($0).inserted } ?? false }
    }

    private static func words(in text: String) -> Set<String> {
        Set(text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count > 2 })
    }

    /// The day is enough: the time has no zone, and some servers leave it out.
    private static func date(from text: String) -> Date? {
        try? Date(String(text.prefix(10)), strategy: .iso8601.year().month().day())
    }
}
