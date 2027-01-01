import HearthDomain
import SwiftUI

/// One passage of a reference file that a reply cited, as it is listed under the reply.
struct FileSourceViewConfiguration: Hashable, Identifiable {
    /// The number the reply cites the passage by.
    let id: Int
    /// The file's name and where in it the passage is: "Seed catalogue.pdf, p. 12".
    let title: String
    /// The same, with its number, as it is read aloud.
    let label: String
    let source: DocumentSource

    /// The cited passages in the order of their numbers.
    static func list(from sources: [DocumentSource]) -> [FileSourceViewConfiguration] {
        sources.map { source in
            let place = place(of: source)
            return FileSourceViewConfiguration(
                id: source.number,
                title: Strings.fileSource(name: source.name, place: place),
                label: Strings.fileSourceLabel(number: source.number, name: source.name, place: place),
                source: source
            )
        }
    }

    /// Where in its file a passage is: its page, or for a file without pages its place among the passages.
    static func place(of source: DocumentSource) -> String {
        source.page.map(Strings.fileSourcePage) ?? Strings.fileSourcePassage(source.ordinal)
    }

    /// What the passage's sheet says beneath the kept beginning of a passage it cannot show whole, and why:
    /// that the file has gone, or that the file is there and the passage is not where it was. `nil` for a
    /// passage shown whole.
    static func note(for found: CitedPassageKind) -> String? {
        switch found {
        case .whole:
            nil
        case .elsewhere:
            Strings.fileSourceElsewhere
        case .fileGone:
            Strings.fileSourceGone
        }
    }
}

extension DocumentSourceWording {
    /// The app's own words for the cited passages of a chat that is shared.
    static let app = DocumentSourceWording(heading: Strings.fileSourcesTitle) { FileSourceViewConfiguration.place(of: $0) }
}

/// Reads the passage a reply cited out of the file it came from, for showing it whole.
struct CitedPassageReader: Sendable {
    /// The passage, or why it cannot be shown whole: its file has gone, or the file no longer has it there.
    let read: @Sendable (DocumentSource) async -> CitedPassageKind

    /// Finds no file.
    static let none = CitedPassageReader { _ in .fileGone }

    /// The passages of the files the given store keeps.
    static func live(projects: ProjectStore) -> CitedPassageReader {
        CitedPassageReader { await projects.citedPassage(for: $0) }
    }
}

extension EnvironmentValues {
    /// Where the passages a reply cited are read from. Finds none by default.
    @Entry var citedPassages: CitedPassageReader = .none
}

/// The passages of the project's files a reply cited, under its words: a heading and a list of them, each opening
/// the passage itself. It is laid out as the web pages a reply was written from are (`ReplySourcesSection`).
struct ReplyFilesSection: View {
    let sources: [FileSourceViewConfiguration]

    @State private var shown: FileSourceViewConfiguration?

    var body: some View {
        VStack(alignment: .leading, spacing: HearthSpacing.s10) {
            Text(Strings.fileSourcesHeading)
                .font(.hearth(.body))
                .foregroundStyle(HearthColor.ink)
                .accessibilityAddTraits(.isHeader)
            ForEach(sources) { source in
                HStack(alignment: .firstTextBaseline, spacing: HearthSpacing.s8) {
                    Text(verbatim: "•")
                        .font(.hearth(.body))
                        .foregroundStyle(HearthColor.ink)
                        .accessibilityHidden(true)
                    Button(action: { shown = source }, label: {
                        Text(source.title)
                            .font(.hearth(.body))
                            .underline()
                            .foregroundStyle(HearthColor.ink)
                            .lineSpacing(MarkdownSection.paragraphLineSpacing)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    })
                    .buttonStyle(.plain)
                    .accessibilityLabel(source.label)
                }
                .padding(.leading, HearthSpacing.s8)
            }
        }
        .sheet(item: $shown) { source in
            FilePassageSheet(source: source)
        }
    }
}

/// One cited passage, whole: read from the file as it is kept, or, when the file has gone or no longer has the
/// passage where it was, as much of the passage as was kept with the reply, with a line that says which.
private struct FilePassageSheet: View {
    let source: FileSourceViewConfiguration

    /// What was found of the passage; `nil` until the file has been looked for, so that nothing is said of its
    /// having gone before that is known.
    @State private var found: CitedPassageKind?
    @Environment(\.citedPassages) private var citedPassages
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// The passage whole, once it has been found.
    private var passage: String? {
        guard case .whole(let text) = found else {
            return nil
        }
        return text
    }

    var body: some View {
        let note = found.flatMap(FileSourceViewConfiguration.note)
        VStack(spacing: 0) {
            SheetHeader(title: source.title) { dismiss() }
            ScrollView {
                VStack(alignment: .leading, spacing: HearthSpacing.s12) {
                    Text(passage ?? source.source.excerpt)
                        .font(.hearth(.body))
                        .foregroundStyle(HearthColor.ink)
                        .lineSpacing(MarkdownSection.paragraphLineSpacing)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(HearthSpacing.s12)
                        .cardSurface()
                    Text(note ?? "")
                        .font(.hearth(.footnote))
                        .foregroundStyle(HearthColor.mute)
                        .folded(note == nil)
                }
                .padding(.horizontal, HearthSpacing.s16)
                .padding(.bottom, HearthSpacing.s24)
            }
        }
        .background(HearthColor.paper.ignoresSafeArea())
        .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [.medium, .large])
        .presentationDragIndicator(.visible)
        .task {
            found = await citedPassages.read(source.source)
        }
    }
}
