import Foundation
import HearthData
import os

/// How the domain reads and writes the texts of projects' reference files, each kept apart from its project so
/// that it is read only when a chat needs it.
public struct ProjectDocumentProvider: Sendable {
    /// The text of one file of a project; `nil` when it is not there or cannot be read.
    public let load: @Sendable (Project.ID, AttachedDocument.ID) async -> String?
    /// Writes a file's text in place of any already kept for it.
    public let save: @Sendable (String, Project.ID, AttachedDocument.ID) async throws -> Void
    /// Removes the texts of the given files of a project. Removing one that is not there is not an error.
    public let delete: @Sendable (Project.ID, [AttachedDocument.ID]) async throws -> Void
    /// Removes every text kept for a project.
    public let deleteProject: @Sendable (Project.ID) async throws -> Void
    /// Removes every text of every project, as when everything is erased.
    public let deleteAll: @Sendable () async throws -> Void

    public init(
        load: @escaping @Sendable (Project.ID, AttachedDocument.ID) async -> String?,
        save: @escaping @Sendable (String, Project.ID, AttachedDocument.ID) async throws -> Void,
        delete: @escaping @Sendable (Project.ID, [AttachedDocument.ID]) async throws -> Void,
        deleteProject: @escaping @Sendable (Project.ID) async throws -> Void,
        deleteAll: @escaping @Sendable () async throws -> Void
    ) {
        self.load = load
        self.save = save
        self.delete = delete
        self.deleteProject = deleteProject
        self.deleteAll = deleteAll
    }
}

public extension ProjectDocumentProvider {
    /// The folder the texts are kept in, under Application Support.
    static let directoryName = "ProjectDocuments"

    /// Each text as a UTF-8 file named after its document, `<document>.txt`, in a folder named after its project,
    /// all in one folder beside `Projects`. They are the user's own and are backed up with the rest.
    ///
    /// - Parameter directoryURL: The folder that holds the projects' folders.
    static func live(
        directoryURL: URL = URL.applicationSupportDirectory.appending(path: directoryName, directoryHint: .isDirectory)
    ) -> ProjectDocumentProvider {
        let files: @Sendable (Project.ID) -> FileStoreService = { projectID in
            FileStoreService(directoryURL: directoryURL.appending(path: projectID.rawValue.uuidString, directoryHint: .isDirectory))
        }
        return ProjectDocumentProvider(
            load: { projectID, id in
                files(projectID).loadNow(name: fileName(for: id)).flatMap { String(bytes: $0, encoding: .utf8) }
            },
            save: { text, projectID, id in
                try await files(projectID).save(Data(text.utf8), name: fileName(for: id))
            },
            delete: { projectID, ids in
                for id in ids {
                    try await files(projectID).delete(name: fileName(for: id))
                }
            },
            deleteProject: { try await files($0).deleteAll() },
            deleteAll: { try await FileStoreService(directoryURL: directoryURL).deleteAll() }
        )
    }

    /// Texts kept only while the app runs: for tests, and for a store that is given nowhere else to keep them.
    static func inMemory() -> ProjectDocumentProvider {
        let texts = OSAllocatedUnfairLock(initialState: [Project.ID: [AttachedDocument.ID: String]]())
        return ProjectDocumentProvider(
            load: { projectID, id in texts.withLock { $0[projectID]?[id] } },
            save: { text, projectID, id in texts.withLock { $0[projectID, default: [:]][id] = text } },
            delete: { projectID, ids in texts.withLock { kept in ids.forEach { kept[projectID]?[$0] = nil } } },
            deleteProject: { projectID in texts.withLock { $0[projectID] = nil } },
            deleteAll: { texts.withLock { $0 = [:] } }
        )
    }

    private static func fileName(for id: AttachedDocument.ID) -> String {
        "\(id.rawValue.uuidString).txt"
    }
}

/// Some of the saved projects could not be read at this launch: the texts of their files could not be moved out
/// of them. Those that were read come with it, and are shown; the others are still on disk, as they were, and
/// nothing may be taken for the whole of what is saved: sync, which would weigh a copy from another device
/// against a project that looks not to be here, does not run.
public struct ProjectsNotAllReadError: Error, Sendable {
    /// The projects that were read.
    public let read: [Project]

    public init(read: [Project]) {
        self.read = read
    }
}

/// A saved project read only as far as moving its texts needs: the text each of its files still holds.
private struct EmbeddedProject: Decodable {
    struct File: Decodable {
        let id: AttachedDocument.ID
        let text: String?
    }

    let documents: [File]?
}

/// Moves the texts of reference files out of the projects that were saved holding them, into files of their own.
///
/// A project saved by an earlier version of the app is one JSON file with every file's text inside it. Each such
/// text is first written to its own file, and only when all of a project's are written is the project saved again
/// without them. Stopped part-way, by a crash or a full disk, the project still holds every text, and the next
/// launch does the same work again and finishes it: nothing is ever taken out of a project before it is safe
/// elsewhere. A project already moved is passed over, so running it again changes nothing.
struct ProjectDocumentMigration: Sendable {
    /// Writes a file's text to the file kept for it.
    let saveText: @Sendable (String, Project.ID, AttachedDocument.ID) async throws -> Void
    /// Saves a project in place of the copy that held the texts.
    let saveProject: @Sendable (Project) async throws -> Void

    /// The projects in the given saved files, with the texts any of them held moved out first. A file that is not
    /// a project is passed over, as is a project whose texts could not all be written, which stays on disk as it
    /// was for the next launch to move.
    ///
    /// - Throws: `ProjectsNotAllReadError`, with the projects that were read, if any project's texts could not
    ///   be moved: what is returned otherwise is every project that is saved.
    func projects(in files: [Data]) async throws -> [Project] {
        var projects: [Project] = []
        var unmovedCount = 0
        for file in files {
            guard let project = try? JSONDecoder().decode(Project.self, from: file) else {
                continue
            }
            do {
                try await move(textsIn: file, of: project)
                projects.append(project)
            } catch {
                unmovedCount += 1
                Logger(for: ProjectDocumentMigration.self).error("A project's files could not be moved: \(error.localizedDescription, privacy: .public)")
            }
        }
        guard unmovedCount == 0 else {
            throw ProjectsNotAllReadError(read: projects)
        }
        return projects
    }

    /// Writes each text the saved file still holds to a file of its own, then saves the project without them.
    private func move(textsIn file: Data, of project: Project) async throws {
        let held = ((try? JSONDecoder().decode(EmbeddedProject.self, from: file))?.documents ?? []).filter { $0.text != nil }
        guard !held.isEmpty else {
            return
        }
        for document in held {
            try await saveText(document.text ?? "", project.id, document.id)
        }
        try await saveProject(project)
    }
}
