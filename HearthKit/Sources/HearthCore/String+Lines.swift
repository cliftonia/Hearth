import Foundation

public extension StringProtocol {
    /// The text on one line: each line break, and any run of them, becomes a single space.
    var singleLine: String {
        split(whereSeparator: \.isNewline).joined(separator: " ")
    }

    /// The first line that holds anything; empty for a text with none.
    var firstLine: String {
        let lines: [SubSequence] = split(whereSeparator: \.isNewline)
        return lines.first.map { String($0) } ?? ""
    }

    /// The words of the text a single space apart, with nothing before the first or after the last.
    var collapsingWhitespace: String {
        split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
