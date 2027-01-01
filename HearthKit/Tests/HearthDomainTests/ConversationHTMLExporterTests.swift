import Foundation
@testable import HearthDomain
import Testing

/// How a reply's Markdown is written out as HTML.
struct MarkdownHTMLTransformerTests {
    @Test(arguments: [
        ("# Title", "<h3>Title</h3>"),
        ("##### Deep", "<h6>Deep</h6>"),
        ("**Bold** and *italic* and ~~gone~~", "<p><strong>Bold</strong> and <em>italic</em> and <del>gone</del></p>"),
        ("Run `ls -l` now", "<p>Run <code>ls -l</code> now</p>"),
        ("```swift\nlet a = 1 < 2\n```", "<pre><code class=\"language-swift\">let a = 1 &lt; 2</code></pre>"),
        ("- one\n- two", "<ul>\n<li>one</li>\n<li>two</li>\n</ul>"),
        ("1. one\n2. two", "<ol>\n<li>one</li>\n<li>two</li>\n</ol>"),
        ("> quoted", "<blockquote><p>quoted</p></blockquote>"),
        ("See [the docs](https://example.com/a?b=1&c=2)", "<p>See <a href=\"https://example.com/a?b=1&amp;c=2\" rel=\"noopener noreferrer\">the docs</a></p>"),
        ("| A | B |\n|---|---|\n| 1 | **2** |", """
        <div class="table"><table>
        <thead><tr><th>A</th><th>B</th></tr></thead>
        <tbody>
        <tr><td>1</td><td><strong>2</strong></td></tr>
        </tbody>
        </table></div>
        """),
        ("$$x^2$$", "<p class=\"math\">x²</p>"),
        ("---", "<hr>"),
        ("first\nsecond", "<p>first<br>\nsecond</p>")
    ])
    func `each Markdown construct becomes its element`(markdown: String, html: String) {
        #expect(MarkdownHTMLTransformer().html(from: markdown) == html)
    }

    @Test func `markup written in a reply comes out as text, never as markup`() {
        let reply = "Hi <script>alert('x')</script> & <img src=x onerror=\"y\">\n\n```\n</code></pre><script>z</script>\n```"

        let html = MarkdownHTMLTransformer().html(from: reply)

        #expect(!html.contains("<script"))
        #expect(!html.contains("<img"))
        #expect(html.contains("&lt;script&gt;alert(&#39;x&#39;)&lt;/script&gt; &amp; &lt;img src=x onerror=&quot;y&quot;&gt;"))
        #expect(html.contains("<pre><code>&lt;/code&gt;&lt;/pre&gt;&lt;script&gt;z&lt;/script&gt;</code></pre>"))
    }

    @Test func `a quote in a code block's language cannot end its attribute`() {
        let html = MarkdownHTMLTransformer().html(from: "```swift\" onclick=\"x\ncode\n```")

        #expect(html == "<pre><code class=\"language-swift&quot; onclick=&quot;x\">code</code></pre>")
    }

    @Test func `a mark joined to a bracket or a quote does not carry it past the escaping`() {
        let transformer = MarkdownHTMLTransformer()

        #expect(transformer.html(fromPlainText: "pre\u{0600}<script>") == "pre\u{0600}&lt;script&gt;")
        // The address is made a link, as the chat makes it one; the tag around it stays words.
        #expect(transformer.html(from: "\u{0600}<form action=https://evil.example \u{0600}>")
            == "<p>\u{0600}&lt;form action=<a href=\"https://evil.example\" rel=\"noopener noreferrer\">https://evil.example</a> \u{0600}&gt;</p>")
        #expect(transformer.html(from: "```x\"\u{0301} style=\"position:fixed\ncode\n```")
            == "<pre><code class=\"language-x&quot;\u{0301} style=&quot;position:fixed\">code</code></pre>")
    }

    @Test func `a picture in a reply leaves its words and no mark where it stood`() {
        let transformer = MarkdownHTMLTransformer()

        #expect(transformer.html(from: "Before ![](http://e/x) after") == "<p>Before  after</p>")
        #expect(!transformer.html(from: "![cat](http://e/x)").contains("\u{FFFC}"))
        #expect(!transformer.html(from: "![cat](http://e/x)").contains("http"))
    }

    @Test(arguments: [
        "javascript:alert(1)", "JAVASCRIPT:alert(1)", "JaVaScRiPt:alert(1)", "//evil.example/a", "tel:112", "file:///etc/passwd", "data:text/html,x",
        "hearth://new"
    ])
    func `a link that does not lead to a web page is left as its words`(target: String) {
        let html = MarkdownHTMLTransformer().html(from: "Tap [here](\(target)) now")

        #expect(html == "<p>Tap here now</p>")
    }
}

/// How a conversation is written out as a web page.
struct ConversationHTMLExporterTests {
    private static let moment = Date(timeIntervalSince1970: 1_800_000_000)

    private func makeTestSubject() -> ConversationHTMLExporter {
        ConversationHTMLExporter(wording: ConversationHTMLExporter.Wording(
            userLabel: "You",
            assistantLabel: "Hearth",
            untitled: "New chat",
            sources: "Sources",
            picture: "Picture",
            pictureLeftOut: "Picture left out",
            date: { "on \(Int($0.timeIntervalSince1970))" },
            footer: { "Exported from Hearth \($0)" }
        ))
    }

    @Test func `the page has the title, the date, each message under its speaker, and the footer`() {
        let conversation = Conversation(
            title: "Tea <b>& cake</b>",
            messages: [
                Message(role: .user, text: "Which *tea*?\nGreen?", documents: [AttachedDocument(name: "menu \"a\".txt", text: "SECRET TEXT")]),
                Message(role: .assistant, text: "**Green.**"),
                Message(role: .assistant, text: "")
            ],
            createdAt: Date(timeIntervalSince1970: 1_700_000_000)
        )

        let html = makeTestSubject().html(for: conversation, now: Self.moment)

        #expect(html.hasPrefix("<!DOCTYPE html>\n<html>\n<head>\n<meta charset=\"utf-8\">"))
        #expect(html.contains("<title>Tea &lt;b&gt;&amp; cake&lt;/b&gt;</title>"))
        #expect(html.contains("<h1>Tea &lt;b&gt;&amp; cake&lt;/b&gt;</h1>\n<p class=\"date\"><time datetime=\"2023-11-14T22:13:20Z\">on 1700000000</time></p>"))
        // The user's words are shown as written, a reply is laid out from its Markdown, and an empty reply is left out.
        #expect(html.contains("""
        <main>
        <section class="message user">
        <h2>You</h2>
        <p class="file">menu &quot;a&quot;.txt</p>
        <p>Which *tea*?<br>
        Green?</p>
        </section>
        <section class="message assistant">
        <h2>Hearth</h2>
        <p><strong>Green.</strong></p>
        </section>
        </main>
        """))
        #expect(html.contains("<footer>\n<p>Exported from Hearth on 1800000000</p>\n</footer>"))
        #expect(!html.contains("SECRET TEXT"))
    }

    @Test(arguments: ["\u{0600}<img src=x>", "\"\u{0301} onx=1"])
    func `markup hidden behind a joining mark is escaped wherever the chat's words go`(attack: String) throws {
        let source = SearchSource(title: attack, url: try #require(URL(string: "https://docs.example/")), snippet: "")
        let conversation = Conversation(title: attack, messages: [
            Message(role: .user, text: attack, documents: [AttachedDocument(name: attack, text: "")]),
            Message(role: .assistant, text: "\(attack)\n\n```\(attack)\ncode\n```\n\n| \(attack) |\n|---|\n| \(attack) |", sources: [source])
        ])

        let html = makeTestSubject().html(for: conversation, now: Self.moment)

        #expect(!html.contains("<img"))
        #expect(!html.contains("\" onx=") && !html.contains("\"\u{0301} onx="))
        // Every quote the page holds besides its own opens or closes one of its own attributes.
        let own = /(class|charset|name|content|http-equiv|datetime|href|rel)="[^"<>]*"/
        let body = try #require(html.components(separatedBy: "</style>").last)
        #expect(!body.replacing(own, with: "").contains("\""))
    }

    @Test func `the page runs no script and fetches nothing`() {
        let conversation = Conversation(messages: [Message(role: .assistant, text: "![cat](https://example.com/cat.png) <script src=\"https://x.example/a.js\"></script>")])

        let html = makeTestSubject().html(for: conversation, now: Self.moment)

        #expect(html.contains("<title>New chat</title>"))
        #expect(html.contains("content=\"default-src 'none'; img-src data:; style-src 'unsafe-inline'; form-action 'none'; base-uri 'none'\""))
        #expect(!html.contains("<script"))
        #expect(!html.contains("src=\"http"))
        #expect(!html.contains("url("))
        #expect(!html.contains("@import"))
        #expect(!html.contains("<link"))
    }

    @Test func `the versions set aside and what a model thought are left out`() {
        let other = ReplyVersion(text: "EARLIER ATTEMPT", thinking: "EARLIER THOUGHT")
        let shown = Message(role: .assistant, text: "Shown reply", thinking: "PRIVATE THOUGHT", otherVersions: [other], versionIndex: 1)
        let branch = MessageBranch(parentID: nil, messages: [Message(role: .user, text: "SET ASIDE QUESTION")])
        let conversation = Conversation(messages: [Message(role: .user, text: "Asked"), shown], branches: [branch])

        let html = makeTestSubject().html(for: conversation, now: Self.moment)

        #expect(html.contains("<p>Shown reply</p>"))
        for hidden in ["EARLIER ATTEMPT", "EARLIER THOUGHT", "PRIVATE THOUGHT", "SET ASIDE QUESTION"] {
            #expect(!html.contains(hidden))
        }
    }

    @Test func `sources are a numbered list of links, and one that is no web page is named without a link`() throws {
        let web = SearchSource(title: "Docs <1>", url: try #require(URL(string: "https://docs.example/ps?a=1&b=2")), snippet: "SNIPPET")
        let other = SearchSource(title: "Local", url: try #require(URL(string: "javascript:alert(1)")), snippet: "")
        let conversation = Conversation(messages: [Message(role: .assistant, text: "Nothing.", sources: [web, other])])

        let html = makeTestSubject().html(for: conversation, now: Self.moment)

        #expect(html.contains("""
        <h3 class="sources">Sources</h3>
        <ol class="sources">
        <li><a href="https://docs.example/ps?a=1&amp;b=2" rel="noopener noreferrer">Docs &lt;1&gt;</a></li>
        <li>Local</li>
        </ol>
        """))
        #expect(!html.contains("javascript:"))
        #expect(!html.contains("SNIPPET"))
    }

    @Test func `pictures are written into the page until it holds as much as it may`() {
        let small = Data([0xFF, 0xD8, 0xFF, 0xD9])
        let large = Data(count: 8 * 1024 * 1024)
        let conversation = Conversation(messages: [
            Message(role: .user, text: "Look", imagesJPEG: [small, large]),
            // The second large picture would take the page past its budget; the small one after it still fits.
            Message(role: .assistant, text: "A *picture*", imagesJPEG: [large, small])
        ])

        let html = makeTestSubject().html(for: conversation, now: Self.moment)

        #expect(html.components(separatedBy: "<figure><img alt=\"Picture\" src=\"data:image/jpeg;base64,/9j/2Q==\"></figure>").count == 3)
        #expect(html.components(separatedBy: "<img ").count == 4)
        #expect(html.components(separatedBy: "<p class=\"left-out\">Picture left out</p>").count == 2)
        // The words beside a picture the app made are shown as written, as in the chat.
        #expect(html.contains("<p>A *picture*</p>"))
        #expect(html.utf8.count < 25 * 1024 * 1024)
    }
}

/// How a shared chat's file is named.
struct ExportFileNameTests {
    @Test(arguments: [
        ("Trip to Rome", "Trip to Rome"),
        ("a/b\\c:d", "a b c d"),
        ("../../etc/passwd", "etc passwd"),
        (".hidden.file.html", "hidden file html"),
        ("Plans 🎉 for 2027 – Zürich_東京", "Plans for 2027 Zürich_東京"),
        ("  spaced \n out\t", "spaced out"),
        ("", "Chat"),
        ("🎉🔥", "Chat"),
        ("...", "Chat")
    ])
    func `a title becomes a safe file name`(title: String, name: String) {
        #expect(ExportFileName.stem(from: title, fallback: "Chat") == name)
    }

    @Test func `a slash joined to a letter before it is still taken out`() {
        // U+0D4E is a letter that joins what follows it into one character.
        #expect(ExportFileName.stem(from: "a\u{0D4E}/..\u{0D4E}/b", fallback: "Chat") == "a\u{0D4E} \u{0D4E} b")
    }

    @Test(arguments: [
        ("---", "Chat"), ("_", "Chat"), ("\u{0301}\u{0301}", "Chat"), ("-rf", "rf"), ("CON", "_CON"), ("nul", "_nul"),
        ("Com1", "_Com1"), ("COM0", "COM0"), ("console", "console")
    ])
    func `a name of no letters, one read as an option and one a device keeps are made safe`(title: String, name: String) {
        #expect(ExportFileName.stem(from: title, fallback: "Chat") == name)
    }

    @Test func `a long title in a script of many bytes to a character stays inside what a file name may hold`() {
        let stem = ExportFileName.stem(from: String(repeating: "क्ष्म्य", count: 80), fallback: "Chat")

        #expect(stem.utf8.count <= 200)
        #expect(stem.utf8.count > 150)
        #expect(String(repeating: "क्ष्म्य", count: 80).hasPrefix(stem))
    }

    @Test func `a very long title is cut, and does not end in a space`() {
        let stem = ExportFileName.stem(from: String(repeating: "word ", count: 100), fallback: "Chat")

        #expect(stem.count == 59)
        #expect(stem.hasSuffix("word"))
    }
}
