import Foundation
import HearthData

public extension Project {
    /// A project from its synced body, which holds the texts of its reference files: what the project keeps of
    /// each is measured from its text, and the texts are for the caller to store (`AttachedDocument.files(from:)`).
    ///
    /// - Parameter updatedAt: The envelope's `updatedAt`, which is when the project last changed.
    init(from dto: ProjectBodyDTO, id: Project.ID, updatedAt: Date) {
        self.init(from: dto, files: AttachedDocument.files(from: dto), id: id, updatedAt: updatedAt)
    }

    /// A project from its synced body and the files already read from it, so that each file is read once and
    /// keeps the one identifier.
    init(from dto: ProjectBodyDTO, files: [AttachedDocument], id: Project.ID, updatedAt: Date) {
        self.init(
            id: id,
            name: dto.name ?? "",
            instructions: dto.instructions ?? "",
            documents: files.map(ProjectDocument.init(describing:)),
            createdAt: dto.createdAt,
            updatedAt: updatedAt
        )
    }
}

public extension Project {
    /// Whether the project's files are plainly more than the hub takes in one item: every character of a text is
    /// at least a byte of it. Such a project is kept on this device and not sent.
    var isPlainlyTooLargeToSync: Bool {
        documentsLength > SyncWire.maximumItemBytes
    }
}

public extension AttachedDocument {
    /// The reference files of a synced project's body, with their texts. A file listed twice is kept once.
    static func files(from dto: ProjectBodyDTO) -> [AttachedDocument] {
        var seen: Set<AttachedDocument.ID> = []
        return (dto.documents ?? []).map(AttachedDocument.init(from:)).filter { seen.insert($0.id).inserted }
    }
}

public extension ProjectBodyDTO {
    /// The body to sync: exactly what it was when a project held its files' texts itself.
    ///
    /// - Parameter files: The project's reference files with their texts, read from where they are kept.
    init(from project: Project, files: [AttachedDocument]) {
        self.init(
            schema: SyncWire.schema,
            name: project.name,
            instructions: project.instructions,
            documents: files.map(DocumentDTO.init(from:)),
            createdAt: project.createdAt
        )
    }
}
