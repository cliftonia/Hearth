import Foundation

/// How a file's pages are kept in its text: each page is followed by a form feed, the character plain text has
/// always ended a page with. The pages so travel wherever the text does, a synced project included, and a text
/// with no form feed in it is a file without pages.
public enum DocumentPages {
    /// What ends each page.
    public static let pageEnd: Character = "\u{0C}"

    /// One text of the given pages, in order. Each page is trimmed, has any form feed of its own taken out, and is
    /// followed by `pageEnd`, so that a page with nothing on it still counts.
    public static func text(ofPages pages: [String]) -> String {
        pages.map { page in
            page.filter { $0 != pageEnd }.trimmingCharacters(in: .whitespacesAndNewlines) + String(pageEnd)
        }
        .joined(separator: "\n")
    }

    /// How many pages a text is divided into; `nil` for a text without pages.
    public static func pageCount(of text: String) -> Int? {
        let count = text.utf8.reduce(0) { $0 + ($1 == 0x0C ? 1 : 0) }
        return count == 0 ? nil : count
    }

    /// The page each passage begins on, counting from one, for passages that joined give a text back; `nil` for
    /// each when the text has no pages. A passage begins where its first word does, so one that opens with the end
    /// of the page before is on the page after.
    public static func pages(of passages: [String]) -> [Int?] {
        let total = passages.reduce(0) { $0 + (pageCount(of: $1) ?? 0) }
        guard total > 0 else {
            return passages.map { _ in nil }
        }
        var ended = 0
        return passages.map { passage in
            let lead = passage.prefix { $0.isWhitespace }
            let page = ended + lead.filter { $0 == pageEnd }.count + 1
            ended += passage.filter { $0 == pageEnd }.count
            return min(page, total)
        }
    }
}
