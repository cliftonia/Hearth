import Foundation

/// A message's words without the marks Markdown is written with, for showing a line of it where Markdown is not
/// drawn: beneath a chat a search found, and in the list of bookmarks.
///
/// Unlike `SentenceChunker.speakable`, which leaves out what a voice should not read, nothing that can be read is
/// left out: code keeps its words, and so does a name written with underscores.
public enum MarkdownPlainText {
    /// What is taken out before a table's rules are, and what is put in its place.
    private static let blocks: [(pattern: String, template: String)] = [
        // The line that opens or closes a block of code, with the language it names.
        ("```[^\\n`]*", " "),
        // A link or a picture keeps its words and loses its address. Both are of bounded length and its words hold no
        // open bracket, so that a long run of open brackets is not tried against all that follows it.
        ("!?\\[([^\\]\\[\\n]{0,300})\\]\\([^)\\s\\[\\]]{0,2000}\\)", "$1")
    ]

    /// What is taken out after them, in order.
    private static let marks: [(pattern: String, template: String)] = [
        // What begins a heading, an item of a list or a quotation. Spaces and tabs only: a pattern that may also
        // pass line breaks is tried from every line of a long run of empty ones to every other.
        ("(?m)^[ \\t]*(#{1,6}|[-*+]|>)(?:[ \\t]+|$)", ""),
        ("[*`]|~~", ""),
        // An underscore that stands around words, not inside one.
        ("(?<![\\p{L}\\p{N}])_+|_+(?![\\p{L}\\p{N}])", ""),
        ("\\|", " ")
    ]

    /// What a table's rule is written with, besides its dashes.
    private static let ruleCharacters: Set<Character> = [" ", "\t", ":", "|", "-"]

    /// The text without its marks: emphasis, headings, bullets, quotations, backticks, the addresses of links and
    /// the bars of tables. Line breaks and spaces are left as they are.
    public static func plain(_ markdown: String) -> String {
        replacing(marks, in: withoutRules(replacing(blocks, in: markdown)))
    }

    /// The text with each pattern replaced, in order.
    private static func replacing(_ replacements: [(pattern: String, template: String)], in text: String) -> String {
        replacements.reduce(text) { text, replacement in
            text.replacingOccurrences(of: replacement.pattern, with: replacement.template, options: .regularExpression)
        }
    }

    /// The text with the line of dashes under a table's heading, and a rule across the page, emptied: a line of
    /// nothing but dashes, bars, colons and spaces that has three dashes together. Read line by line, since one
    /// pattern for it is tried from every dash of a long line to every other.
    private static func withoutRules(_ text: String) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.contains("---") && $0.allSatisfy(ruleCharacters.contains) ? "" : $0 }
            .joined(separator: "\n")
    }
}
