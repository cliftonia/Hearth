import HearthDomain
import SwiftUI

/// How a project's files stand outside its sheet, asked of the stores that know.
struct ProjectFileStatus {
    /// Whether reference files are read for searching by meaning at this moment.
    var isReading: @MainActor () -> Bool = { false }
    /// How many passages of a file have been read; `nil` for one not begun.
    var readingProgress: @MainActor (AttachedDocument.ID) -> MeaningIndexProgress? = { _ in nil }
    var isSyncOn: @MainActor () -> Bool = { false }
    /// Whether the hub refused the project as too large when it was last sent.
    var isTooLargeToSync: @MainActor (Project.ID) -> Bool = { _ in false }
}

/// How the reading of a file for searching by meaning stands.
enum ProjectFileReadingKind: Hashable {
    /// It is not read at all, as while that search is off or the project's files are short enough to give whole.
    case notRead
    /// It is waiting its turn.
    case waiting
    /// So many of its passages are read; all of them once it is ready.
    case underway(MeaningIndexProgress)
}

/// One file in the project sheet's list: its name, and under it its size and how the reading of it stands.
struct ProjectFileRowViewConfiguration: Hashable, Identifiable {
    let id: AttachedDocument.ID
    let name: String
    let detail: String

    init(document: ProjectDocument, reading: ProjectFileReadingKind) {
        id = document.id
        name = document.name
        let size = document.pageCount.map(Strings.projectFilePages) ?? Strings.projectFileWords(document.wordCount)
        detail = ProjectFileWording.state(of: reading).map { Strings.projectFileDetail(size: size, state: $0) } ?? size
    }
}

/// The words the project sheet says of its files. Pure, so that it is tested without a screen.
enum ProjectFileWording {
    /// How many refused files a notice names before it only counts the rest.
    static let namedRefusalCount = 5

    /// How the reading of a file stands, in a few words; `nil` for a file that is not read at all.
    static func state(of reading: ProjectFileReadingKind) -> String? {
        switch reading {
        case .notRead:
            nil
        case .waiting:
            Strings.projectFileWaiting
        case .underway(let progress):
            progress.read < progress.total ? Strings.projectFileReading(number: progress.read, total: progress.total) : Strings.projectFileReady
        }
    }

    /// Why each file that was not added was not, a line for each, the first few by name.
    static func notice(for refusals: [FileRefusal]) -> String {
        var lines = refusals.prefix(namedRefusalCount).map(line)
        if refusals.count > namedRefusalCount {
            lines.append(Strings.filesRefusedMore(refusals.count - namedRefusalCount))
        }
        return lines.joined(separator: "\n")
    }

    private static func line(for refusal: FileRefusal) -> String {
        switch refusal.kind {
        case .unreadable:
            Strings.fileRefusedUnreadable(refusal.name)
        case .notText:
            Strings.fileRefusedNotText(refusal.name)
        case .scanned:
            Strings.fileRefusedScanned(refusal.name)
        case .empty:
            Strings.fileRefusedEmpty(refusal.name)
        case .tooLong:
            Strings.fileRefusedTooLong(refusal.name)
        }
    }
}

/// One file's row in the project sheet: its mark, its name over its size and state, and the button that removes it.
struct ProjectFileRow: View {
    private static let removeButtonSide: CGFloat = 28

    let file: ProjectFileRowViewConfiguration
    let removeAction: () -> Void

    var body: some View {
        HStack(spacing: HearthSpacing.s10) {
            Image(systemName: "doc.text")
                .font(.hearth(.body))
                .foregroundStyle(HearthColor.pine)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: HearthSpacing.s2) {
                Text(file.name)
                    .font(.hearth(.body))
                    .foregroundStyle(HearthColor.ink)
                    .lineLimit(1)
                Text(file.detail)
                    .font(.hearth(.footnote))
                    .foregroundStyle(HearthColor.mute)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            Button(action: removeAction, label: {
                Image(systemName: "xmark")
                    .font(.hearth(.footnote).weight(.semibold))
                    .foregroundStyle(HearthColor.mute)
                    .frame(width: Self.removeButtonSide, height: Self.removeButtonSide)
                    .minimumHitTarget()
            })
            // Without this the whole row would be the button, as a form makes of a row with one button in it.
            .buttonStyle(.borderless)
            .accessibilityLabel(Strings.removeFileNamed(file.name))
        }
        .swipeActions {
            Button(Strings.delete, role: .destructive, action: removeAction)
        }
    }
}
