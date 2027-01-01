import Foundation
import HearthCore

/// A line of a message to show beneath a chat found by a search: the part of the message from just before the
/// first place that answers the search, with every such place in it, for showing them stronger.
///
/// The message is shown without Markdown's marks (`MarkdownPlainText`), its words a single space apart. The line
/// begins at most `lead` characters before the first match, at the beginning of a word, so that the match shows
/// however narrow the row. It is at most `length` characters long and ends between words where it can, with
/// `ellipsis` at each end where something was left out.
public struct ChatSearchSnippet: Hashable, Sendable {
    /// Stands at an end of the line where the message runs on.
    public static let ellipsis = "…"
    /// The most characters of the message in the line, not counting `ellipsis`.
    static let length = 120
    /// How many characters before the first match the line begins, at most.
    static let lead = 12

    /// The line: a part of the message's words.
    public let text: String
    /// Where the matches stand in `text`, counted in characters, in order.
    public let emphasis: [Range<Int>]

    /// The line around the first word that begins with one of the words searched for, with every such word marked.
    ///
    /// - Parameters:
    ///   - message: The words of the message.
    ///   - terms: The words searched for, as `ChatSearchWords.terms(of:limit:)` gives them. With none of them in
    ///     the message, the line is the message's beginning.
    public init(of message: String, terms: [String]) {
        let line = MarkdownPlainText.plain(message).collapsingWhitespace
        let words = ChatSearchWords.ranges(in: line)
        let isMatch = { (word: Range<String.Index>) in
            let folded = ChatSearchWords.folded(line[word])
            return terms.contains { ChatSearchWords.matches(folded, term: $0) }
        }
        let window = Self.window(in: line, around: words.first(where: isMatch), words: words)
        // Only the words in the line are looked at again, however long the message is.
        self.init(line: line, window: window, marks: words.filter { $0.overlaps(window) && isMatch($0) })
    }

    /// The line around the first place the message holds the given text, whatever the case or accents, with every
    /// such place marked: for a search that goes by what was typed as it stands, not by its words.
    public init(of message: String, containing needle: String) {
        let line = MarkdownPlainText.plain(message).collapsingWhitespace
        let first = line.range(of: needle, options: ChatSearchWords.folding)
        let window = Self.window(in: line, around: first, words: ChatSearchWords.ranges(in: line))
        var marks: [Range<String.Index>] = []
        var rest = window
        while let found = line.range(of: needle, options: ChatSearchWords.folding, range: rest), !found.isEmpty {
            marks.append(found)
            rest = found.upperBound..<window.upperBound
        }
        self.init(line: line, window: window, marks: marks)
    }

    /// The given part of a line, and where the given places stand in it.
    private init(line: String, window: Range<String.Index>, marks: [Range<String.Index>]) {
        let hasLead = window.lowerBound > line.startIndex
        var piece = line[window]
        // Only a space at the end is dropped: anything dropped from the beginning would move every place after it.
        while piece.last == " " {
            piece.removeLast()
        }
        text = (hasLead ? Self.ellipsis : "") + piece + (window.upperBound < line.endIndex ? Self.ellipsis : "")
        emphasis = marks.map { mark in
            let clipped = mark.clamped(to: piece.startIndex..<piece.endIndex)
            let start = piece.distance(from: piece.startIndex, to: clipped.lowerBound) + (hasLead ? Self.ellipsis.count : 0)
            return start..<start + line.distance(from: clipped.lowerBound, to: clipped.upperBound)
        }
    }

    /// The part of the line to show: from the beginning of the first word that begins within `lead` characters
    /// before the match, or from the match itself if no word begins there, for `length` characters. It ends before
    /// a word it would cut through, unless that word holds the match. With no match it is the line's beginning.
    private static func window(in line: String, around first: Range<String.Index>?, words: [Range<String.Index>]) -> Range<String.Index> {
        var start = line.startIndex
        if let first, let led = line.index(first.lowerBound, offsetBy: -lead, limitedBy: line.startIndex), led > line.startIndex {
            start = min(words.first { $0.lowerBound >= led }?.lowerBound ?? first.lowerBound, first.lowerBound)
        }
        guard let end = line.index(start, offsetBy: length, limitedBy: line.endIndex), end < line.endIndex else {
            return start..<line.endIndex
        }
        guard let cut = words.first(where: { $0.lowerBound < end && end < $0.upperBound }), cut.lowerBound > start,
              !(first.map(cut.overlaps) ?? false) else {
            return start..<end
        }
        return start..<cut.lowerBound
    }
}
