import Foundation
@testable import HearthUI
import Testing

/// Text is kept once it is read, unless it is still being written, when every state of it would be kept in vain.
@MainActor
struct ParsedMarkdownTests {
    /// A text no other test has read, so that what is kept of it is this test's doing.
    private func makeText() -> String {
        "A **bold** word \(UUID().uuidString)"
    }

    @Test func `text still being written is read without being kept`() {
        let text = makeText()

        let blocks = ParsedMarkdown.blocks(from: text, isStreaming: true)
        let inline = ParsedMarkdown.inline(text, isStreaming: true)

        #expect(blocks.count == 1)
        #expect(String(inline.characters).hasPrefix("A bold word"))
        #expect(!ParsedMarkdown.keepsBlocks(of: text))
        #expect(!ParsedMarkdown.keepsInline(of: text))
    }

    @Test func `finished text is kept`() {
        let text = makeText()

        _ = ParsedMarkdown.blocks(from: text)
        _ = ParsedMarkdown.inline(text)

        #expect(ParsedMarkdown.keepsBlocks(of: text))
        #expect(ParsedMarkdown.keepsInline(of: text))
    }

    @Test func `text kept when finished is still found while another is being written`() {
        let text = makeText()
        let kept = ParsedMarkdown.blocks(from: text)

        #expect(ParsedMarkdown.blocks(from: text, isStreaming: true) == kept)
        #expect(ParsedMarkdown.keepsBlocks(of: text))
    }
}
