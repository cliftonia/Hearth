import Foundation

/// Writes a conversation out as one web page that stands on its own, ready to share or to be printed as a PDF.
///
/// The page holds its own styles and its pictures, and asks for nothing from anywhere else: no scripts, no fonts and
/// no addresses to fetch. Every word of the chat is escaped, replies are laid out by `MarkdownHTMLTransformer`, and
/// only the thread on screen is written: neither the versions set aside nor what a model thought before it replied.
public struct ConversationHTMLExporter: Sendable {
    /// The words the page needs besides the chat's own.
    public struct Wording: Sendable {
        /// The name over each of the user's messages, and over each reply.
        public let userLabel: String
        public let assistantLabel: String
        /// The title used when the conversation has none.
        public let untitled: String
        /// The heading over a reply's sources.
        public let sources: String
        /// What a picture is called for someone who cannot see it.
        public let picture: String
        /// What stands in place of a picture that was left out to keep the file small.
        public let pictureLeftOut: String
        /// A moment written out as the reader's region writes one.
        public let date: @Sendable (Date) -> String
        /// The page's last line, given the moment of export already written out.
        public let footer: @Sendable (String) -> String
        /// The words the passages of reference files a reply cited are listed with.
        public let files: DocumentSourceWording

        public init(
            userLabel: String,
            assistantLabel: String,
            untitled: String,
            sources: String,
            picture: String,
            pictureLeftOut: String,
            date: @escaping @Sendable (Date) -> String,
            footer: @escaping @Sendable (String) -> String,
            files: DocumentSourceWording = .plain
        ) {
            self.userLabel = userLabel
            self.assistantLabel = assistantLabel
            self.untitled = untitled
            self.sources = sources
            self.picture = picture
            self.pictureLeftOut = pictureLeftOut
            self.date = date
            self.footer = footer
            self.files = files
        }
    }

    /// The most bytes of pictures one page holds, counted before they are written as text. Written as Base64 they
    /// take a third more, which keeps a page under the 25 MB that mail services commonly accept as an attachment.
    public static let pictureBudgetBytes = 15 * 1024 * 1024

    private let wording: Wording
    private let markdown = MarkdownHTMLTransformer()

    public init(wording: Wording) {
        self.wording = wording
    }

    /// The page: the chat's title and when it began, each message of the shown thread under who wrote it, and a
    /// last line that says where the page came from and when.
    ///
    /// - Parameter now: The moment of export, for the last line.
    public func html(for conversation: Conversation, now: Date) -> String {
        let title = (conversation.title.isEmpty ? wording.untitled : conversation.title).htmlEscaped
        let began = conversation.createdAt
        var pictureBudget = Self.pictureBudgetBytes
        let messages = conversation.messages.filter { !$0.isEmpty }.map { section(for: $0, pictureBudget: &pictureBudget) }
        return """
        <!DOCTYPE html>
        <html>
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src data:; style-src 'unsafe-inline'; form-action 'none'; base-uri 'none'">
        <title>\(title)</title>
        <style>
        \(Self.styles)
        </style>
        </head>
        <body>
        <header>
        <h1>\(title)</h1>
        <p class="date"><time datetime="\(began.formatted(.iso8601))">\(wording.date(began).htmlEscaped)</time></p>
        </header>
        <main>
        \(messages.joined(separator: "\n"))
        </main>
        <footer>
        <p>\(wording.footer(wording.date(now)).htmlEscaped)</p>
        </footer>
        </body>
        </html>

        """
    }

    // MARK: Messages

    /// One message: who wrote it, the names of its files, its pictures, its words and its sources.
    private func section(for message: Message, pictureBudget: inout Int) -> String {
        let isUser = message.role == .user
        var parts = ["<h2>\((isUser ? wording.userLabel : wording.assistantLabel).htmlEscaped)</h2>"]
        parts += message.documents.map { "<p class=\"file\">\($0.name.htmlEscaped)</p>" }
        parts += message.imagesJPEG.map { picture($0, budget: &pictureBudget) }
        if !message.text.isEmpty {
            // As in the chat: a reply is laid out from its Markdown, and the user's words, like the words beside a
            // picture the app made, are shown as they were written.
            let isMarkdown = !isUser && message.imagesJPEG.isEmpty
            parts.append(isMarkdown ? markdown.html(from: message.text) : "<p>\(markdown.html(fromPlainText: message.text))</p>")
        }
        if !message.sources.isEmpty {
            parts.append(sources(message.sources, isNumbered: message.documentSources.isEmpty))
        }
        if !message.documentSources.isEmpty {
            parts.append(files(message.documentSources))
        }
        return "<section class=\"message \(isUser ? "user" : "assistant")\">\n" + parts.joined(separator: "\n") + "\n</section>"
    }

    /// A picture written into the page itself, or a line in its place once the page holds as much as it may.
    private func picture(_ jpeg: Data, budget: inout Int) -> String {
        guard jpeg.count <= budget else {
            return "<p class=\"left-out\">\(wording.pictureLeftOut.htmlEscaped)</p>"
        }
        budget -= jpeg.count
        return "<figure><img alt=\"\(wording.picture.htmlEscaped)\" src=\"data:image/jpeg;base64,\(jpeg.base64EncodedString())\"></figure>"
    }

    /// The passages of reference files a reply cited, each under the number it was cited by. They are named, not
    /// linked: the files are not part of the page.
    private func files(_ sources: [DocumentSource]) -> String {
        let items = sources.map { "<li>\(wording.files.line(for: $0).htmlEscaped)</li>" }
        return "<h3 class=\"sources\">\(wording.files.heading.htmlEscaped)</h3>\n<ul class=\"sources\">\n" + items.joined(separator: "\n") + "\n</ul>"
    }

    /// A reply's sources as a numbered list. One that does not lead to a web page is named without a link.
    ///
    /// - Parameter isNumbered: Whether a source's place in the list is the number it was cited by. It is not for
    ///   a reply that also cited passages of files, which took some of the numbers, and the list is then plain.
    private func sources(_ sources: [SearchSource], isNumbered: Bool) -> String {
        let items = sources.map { source in
            let title = source.title.htmlEscaped
            guard SearchSource.isWebLink(source.url) else {
                return "<li>\(title)</li>"
            }
            return "<li><a href=\"\(source.url.absoluteString.htmlEscaped)\" rel=\"noopener noreferrer\">\(title)</a></li>"
        }
        let list = isNumbered ? "ol" : "ul"
        return "<h3 class=\"sources\">\(wording.sources.htmlEscaped)</h3>\n<\(list) class=\"sources\">\n" + items.joined(separator: "\n") + "\n</\(list)>"
    }
}
