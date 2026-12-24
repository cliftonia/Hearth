import HearthDomain
import SwiftUI
import UIKit

/// A reply laid out from Markdown: headings, paragraphs, lists, quotes and code, its text open to selection.
struct MarkdownSection: View {
    private static let quoteBarWidth: CGFloat = 3
    static let paragraphLineSpacing: CGFloat = 6

    let markdown: String
    /// Whether the text is still being written. Its last block then changes with every word, and is not kept.
    var isStreaming = false

    var body: some View {
        let blocks = ParsedMarkdown.blocks(from: markdown, isStreaming: isStreaming)
        return VStack(alignment: .leading, spacing: HearthSpacing.s12) {
            ForEach(blocks) { block in
                view(for: block.kind, isWriting: isStreaming && block.id == blocks.last?.id)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // Its words can be selected and copied, not only the whole reply at once. A link is still opened by a tap.
        .textSelection(.enabled)
        // A reply is untrusted text: only links to web pages are opened when tapped.
        .environment(\.openURL, OpenURLAction { url in
            SearchSource.isWebLink(url) ? .systemAction : .discarded
        })
    }

    /// The view for one block of the reply.
    ///
    /// - Parameter isWriting: Whether the block is the one still being written.
    @ViewBuilder
    private func view(for kind: MarkdownBlockKind, isWriting: Bool) -> some View {
        switch kind {
        case .heading(let level, let text):
            Text(Self.inline(text, isStreaming: isWriting))
                .font(HearthFont.heading(level: level))
                .foregroundStyle(HearthColor.ink)
                .accessibilityAddTraits(.isHeader)
        case .paragraph(let text):
            Text(Self.inline(text, isStreaming: isWriting))
                .font(.hearth(.body))
                .foregroundStyle(HearthColor.ink)
                .lineSpacing(Self.paragraphLineSpacing)
        case .code(let language, let text):
            CodeBlockSection(language: language, code: text, isWriting: isWriting)
        case .list(let isOrdered, let items):
            ListSection(isOrdered: isOrdered, items: items, isWriting: isWriting)
        case .quote(let text):
            Text(Self.inline(text, isStreaming: isWriting))
                .font(.hearth(.body))
                .foregroundStyle(HearthColor.mute)
                .padding(.leading, HearthSpacing.s12)
                .overlay(alignment: .leading) {
                    Rectangle().fill(HearthColor.line).frame(width: Self.quoteBarWidth)
                }
        case .table(let header, let rows):
            TableSection(header: header, rows: rows, isWriting: isWriting)
        case .math(let latex):
            ScrollView(.horizontal, showsIndicators: false) {
                Text(MathTransformer().readable(latex))
                    .font(HearthFont.math)
                    .foregroundStyle(HearthColor.ink)
                    .padding(.vertical, HearthSpacing.s4)
            }
            .frame(maxWidth: .infinity, alignment: .center)
        case .rule:
            Hairline()
        }
    }

    /// Bold, italic, inline code and links; text that does not parse is shown as written.
    static func inline(_ text: String, isStreaming: Bool = false) -> AttributedString {
        ParsedMarkdown.inline(text, isStreaming: isStreaming)
    }
}

/// A table set in the reply's own size of text, its heading row bolder, that scrolls sideways when it is wider than
/// the chat. Then its scroll bar shows, flashing as it appears,
/// and its trailing edge fades, so that it is plain there is more to see.
private struct TableSection: View {
    /// How wide the fade is at the edge of a table that runs on past it.
    private static let edgeFadeWidth: CGFloat = 28

    /// A cell and its column, so that `ForEach` can tell equal texts apart.
    private struct Cell: Identifiable {
        let id: Int
        let text: String
    }

    /// A row of cells and its position in the table.
    private struct Row: Identifiable {
        let id: Int
        let cells: [Cell]
    }

    let header: [String]
    let rows: [[String]]
    /// Whether the table is still being written, in which case its last row is not kept: the heading, while there
    /// are no rows yet.
    let isWriting: Bool

    @State private var tableWidth: CGFloat = 0
    @State private var visibleWidth: CGFloat = 0

    var body: some View {
        let runsOn = tableWidth > visibleWidth + 1
        ScrollView(.horizontal) {
            Grid(alignment: .leading, horizontalSpacing: HearthSpacing.s18, verticalSpacing: HearthSpacing.s10) {
                GridRow {
                    ForEach(Self.cells(header)) { cell in
                        Text(MarkdownSection.inline(cell.text, isStreaming: isWriting && rows.isEmpty))
                            .font(.hearth(.body).weight(.semibold))
                            .foregroundStyle(HearthColor.ink)
                    }
                }
                ForEach(rows.enumerated().map { Row(id: $0.offset, cells: Self.cells($0.element)) }) { row in
                    Hairline()
                        .gridCellUnsizedAxes(.horizontal)
                    GridRow {
                        ForEach(row.cells) { cell in
                            Text(MarkdownSection.inline(cell.text, isStreaming: isWriting && row.id == rows.count - 1))
                                .font(.hearth(.body))
                                .foregroundStyle(HearthColor.ink)
                        }
                    }
                }
            }
            .padding(HearthSpacing.s12)
            .onGeometryChange(for: CGFloat.self, of: \.size.width) { tableWidth = $0 }
        }
        .scrollIndicators(runsOn ? .visible : .hidden)
        .scrollIndicatorsFlash(trigger: runsOn)
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { visibleWidth = $0 }
        .mask {
            HStack(spacing: 0) {
                Rectangle()
                LinearGradient(colors: [HearthColor.ink, HearthColor.ink.opacity(0)], startPoint: .leading, endPoint: .trailing)
                    .frame(width: runsOn ? Self.edgeFadeWidth : 0)
            }
        }
        .cardSurface()
    }

    private static func cells(_ texts: [String]) -> [Cell] {
        texts.enumerated().map { Cell(id: $0.offset, text: $0.element) }
    }
}

/// A bulleted or numbered list.
private struct ListSection: View {
    /// An item and its position, which is also its number in an ordered list.
    private struct Item: Identifiable {
        let id: Int
        let text: String
    }

    let isOrdered: Bool
    let items: [String]
    /// Whether the list is still being written, in which case its last item is not kept.
    let isWriting: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: HearthSpacing.s6) {
            ForEach(items.enumerated().map { Item(id: $0.offset, text: $0.element) }) { item in
                HStack(alignment: .firstTextBaseline, spacing: HearthSpacing.s8) {
                    Text(isOrdered ? "\(item.id + 1)." : "•")
                        .font(.hearth(.body).monospacedDigit())
                        .foregroundStyle(HearthColor.mute)
                        .accessibilityHidden(!isOrdered)
                    Text(MarkdownSection.inline(item.text, isStreaming: isWriting && item.id == items.count - 1))
                        .font(.hearth(.body))
                        .foregroundStyle(HearthColor.ink)
                        .lineSpacing(MarkdownSection.paragraphLineSpacing)
                }
            }
        }
    }
}
