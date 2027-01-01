import Foundation

/// Writes a reply's Markdown out as HTML, for a chat shared as a web page: the blocks `MarkdownTransformer` reads and
/// the inline styling the chat itself shows, with every word from the reply escaped.
///
/// Nothing a reply holds is passed through as markup: HTML written in a reply comes out as the text it was written as,
/// and a link is a link only when it leads to a web page.
public struct MarkdownHTMLTransformer: Sendable {
    /// How far a reply's headings are moved down, so that they sit beneath the page's title and the speaker's name.
    private static let headingShift = 2

    public init() {}

    /// The reply as HTML, one element to a block.
    public func html(from markdown: String) -> String {
        MarkdownTransformer().blocks(from: markdown).map { html(for: $0.kind) }.joined(separator: "\n")
    }

    /// Plain text as HTML: escaped, with each line break kept.
    public func html(fromPlainText text: String) -> String {
        text.htmlEscaped.replacingOccurrences(of: "\n", with: "<br>\n")
    }

    // MARK: Blocks

    private func html(for kind: MarkdownBlockKind) -> String {
        switch kind {
        case .heading(let level, let text):
            let tag = "h\(min(level + Self.headingShift, 6))"
            return "<\(tag)>\(inline(text))</\(tag)>"
        case .paragraph(let text):
            return "<p>\(inline(text))</p>"
        case .code(let language, let text):
            let attribute = language.map { " class=\"language-\($0.htmlEscaped)\"" } ?? ""
            return "<pre><code\(attribute)>\(text.htmlEscaped)</code></pre>"
        case .list(let isOrdered, let items):
            let tag = isOrdered ? "ol" : "ul"
            return "<\(tag)>\n" + items.map { "<li>\(inline($0))</li>" }.joined(separator: "\n") + "\n</\(tag)>"
        case .quote(let text):
            return "<blockquote><p>\(inline(text))</p></blockquote>"
        case .table(let header, let rows):
            return table(header: header, rows: rows)
        case .math(let latex):
            return "<p class=\"math\">\(MathTransformer().readable(latex).htmlEscaped)</p>"
        case .rule:
            return "<hr>"
        }
    }

    private func table(header: [String], rows: [[String]]) -> String {
        func row(_ cells: [String], tag: String) -> String {
            "<tr>" + cells.map { "<\(tag)>\(inline($0))</\(tag)>" }.joined() + "</tr>"
        }
        let body = rows.map { row($0, tag: "td") }.joined(separator: "\n")
        return "<div class=\"table\"><table>\n<thead>\(row(header, tag: "th"))</thead>\n<tbody>\n\(body)\n</tbody>\n</table></div>"
    }

    // MARK: Inline

    /// Bold, italic, struck-through text, inline code and links, read as the chat reads them; text that does not parse
    /// is written out as it stands.
    private func inline(_ text: String) -> String {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        let readable = MathTransformer().readableInline(text)
        guard let styled = try? AttributedString(markdown: readable, options: options) else {
            return html(fromPlainText: readable)
        }
        return styled.runs.map { run in
            let intent = run.inlinePresentationIntent ?? []
            // A picture in a reply is not fetched or shown, and the mark Foundation leaves where it stood is dropped.
            let words = String(styled[run.range].characters).replacingOccurrences(of: "\u{FFFC}", with: "")
            var html = intent.contains(.code) ? "<code>\(words.htmlEscaped)</code>" : html(fromPlainText: words)
            for (style, tag) in [(InlinePresentationIntent.stronglyEmphasized, "strong"), (.emphasized, "em"), (.strikethrough, "del")]
            where intent.contains(style) {
                html = "<\(tag)>\(html)</\(tag)>"
            }
            return linked(html, to: run.link)
        }
        .joined()
    }

    /// The words as a link when it leads to a web page. A link to anything else is left as its words alone, since a
    /// reply is untrusted and any other scheme could run a script or open another app.
    private func linked(_ html: String, to url: URL?) -> String {
        guard let url, SearchSource.isWebLink(url) else {
            return html
        }
        return "<a href=\"\(url.absoluteString.htmlEscaped)\" rel=\"noopener noreferrer\">\(html)</a>"
    }
}

extension String {
    /// The text with the five characters that mean something to HTML written as entities, so that it is safe both
    /// between tags and inside a quoted attribute.
    ///
    /// It is read scalar by scalar, not character by character: a `<` that follows a joining mark is one character
    /// with it to Swift, and would pass a comparison of characters unseen, while a browser still reads it as a `<`.
    var htmlEscaped: String {
        var escaped = String.UnicodeScalarView()
        for scalar in unicodeScalars {
            switch scalar {
            case "&":
                escaped.append(contentsOf: "&amp;".unicodeScalars)
            case "<":
                escaped.append(contentsOf: "&lt;".unicodeScalars)
            case ">":
                escaped.append(contentsOf: "&gt;".unicodeScalars)
            case "\"":
                escaped.append(contentsOf: "&quot;".unicodeScalars)
            case "'":
                escaped.append(contentsOf: "&#39;".unicodeScalars)
            // swiftlint:disable:next no_default_case - the switch is over any scalar of text
            default:
                escaped.append(scalar)
            }
        }
        return String(escaped)
    }
}
