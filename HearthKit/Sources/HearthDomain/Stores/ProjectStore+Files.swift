import Foundation
import os

/// What is found of a passage a reply cited, in its file as the file stands now.
public enum CitedPassageKind: Hashable, Sendable {
    /// The passage itself, whole.
    case whole(String)
    /// The file is still in its project, and the passage at that place does not begin as the cited one did: the
    /// file was changed, or the reply was written on a device that cuts this text at other places.
    case elsewhere
    /// No project lists the file any longer, or its text cannot be read whole.
    case fileGone
}

// Reading the texts of a project's reference files, which are kept apart from the project.
public extension ProjectStore {
    /// The reference files of a project with their texts, in the project's order; `nil` when any text cannot be
    /// read, or is not whole, so that a project is never taken for one whose files are empty or shorter than
    /// they are. This is what sync sends.
    func files(of project: Project) async -> [AttachedDocument]? {
        let files = await readableFiles(of: project)
        return files.count == project.documents.count ? files : nil
    }

    /// The reference files of a project whose texts can be read whole, in the project's order, passing over any
    /// whose text is missing or damaged: a chat is given the files that are there rather than none.
    func readableFiles(of project: Project) async -> [AttachedDocument] {
        var files: [AttachedDocument] = []
        for document in project.documents {
            if let text = await wholeText(of: document, in: project.id) {
                files.append(AttachedDocument(id: document.id, name: document.name, text: text))
            }
        }
        if files.count < project.documents.count {
            let missing = project.documents.count - files.count
            Logger(for: ProjectStore.self).error("The texts of \(missing, privacy: .public) listed files could not be read whole")
        }
        return files
    }

    /// Whether a text is kept for one file of a project and can be read, whole or not.
    func hasText(of id: AttachedDocument.ID, in projectID: Project.ID) async -> Bool {
        await documents.load(projectID, id) != nil
    }

    /// The text of one reference file, in whichever project lists it; `nil` when none does, or it cannot be read
    /// or is not whole.
    func text(of id: AttachedDocument.ID) async -> String? {
        for project in projects {
            if let document = project.documents.first(where: { $0.id == id }) {
                return await wholeText(of: document, in: project.id)
            }
        }
        return nil
    }

    /// The passage a reply cited, cut again from its file as the file is kept now, or why it cannot be shown whole.
    /// A long file is cut into its passages away from the main actor.
    func citedPassage(for source: DocumentSource) async -> CitedPassageKind {
        guard let text = await text(of: source.documentID) else {
            return .fileGone
        }
        return await Task.detached { source.passage(in: text) }.value.map(CitedPassageKind.whole) ?? .elsewhere
    }

    /// The text kept for a file, if it is the text the project's record of the file was measured from: `nil`
    /// when none is kept, it cannot be read, or it is not whole.
    ///
    /// A text is whole when it is as long as the record says. One that is empty or cut short, as the power going
    /// while it was written can leave it, is so never shown as the file's text, quoted to a model, or sent to
    /// another device as though the file were that. A text of another length that still comes to the record's
    /// fingerprint is whole too: how many characters a text counts as can change with the system's Unicode
    /// tables, and its fingerprint cannot.
    internal func wholeText(of document: ProjectDocument, in projectID: Project.ID) async -> String? {
        let load = documents.load
        // A book is long to count, so it is counted away from the main actor.
        return await Task.detached {
            guard let text = await load(projectID, document.id) else {
                return nil
            }
            return ProjectStore.isWhole(text, for: document) ? text : nil
        }.value
    }

    /// Whether a text is the one a file's record was measured from: of its length, or failing that of its fingerprint.
    internal nonisolated static func isWhole(_ text: String, for document: ProjectDocument) -> Bool {
        text.count == document.characterCount || MeaningVector.fingerprint(text) == document.fingerprint
    }
}
