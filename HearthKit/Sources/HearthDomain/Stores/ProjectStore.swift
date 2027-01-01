import Foundation
import HearthCore
import Observation
import os

/// Every saved project, most recently changed first, shared by the chat list, the chat and the project sheets.
@MainActor
@Observable
public final class ProjectStore {
    public private(set) var projects: [Project] = []
    /// Told of every change made on this device, for sync. Not told of erasing everything.
    @ObservationIgnored public var onLocalChange: (@MainActor (SyncLocalChangeKind) -> Void)?

    /// Told whenever the reference files of any project were added, replaced or removed, with those that went, so
    /// that what was read of them for searching by meaning is let go of and what is new is read.
    @ObservationIgnored public var onDocumentsChange: (@MainActor (_ removed: [AttachedDocument.ID]) -> Void)?

    let provider: ProjectDataProvider
    /// Makes the store's changes one at a time (`ChangeQueue`): each waits on files being written, and one begun
    /// while another waited would otherwise be made across it.
    let changes = ChangeQueue()
    /// Where the texts of the reference files are kept, apart from the projects.
    let documents: ProjectDocumentProvider
    private let clock: @MainActor () -> Date

    /// - Parameters:
    ///   - documents: Where the texts of reference files are kept. Left out, they are kept only while the app
    ///     runs, which is what a test wants; the app gives the files on the device.
    ///   - clock: The time changes are stamped with.
    public init(
        provider: ProjectDataProvider,
        documents: ProjectDocumentProvider = .inMemory(),
        clock: @escaping @MainActor () -> Date = { Date() }
    ) {
        self.provider = provider
        self.documents = documents
        self.clock = clock
    }

    /// Reads every project from disk, most recently changed first. Where some could not be read
    /// (`ProjectsNotAllReadError`), those that could are listed all the same and the error is passed on, so
    /// that whoever asked knows the list is not the whole of what is saved.
    public func load() async throws {
        do {
            projects = try await provider.loadAll().sorted { $0.updatedAt > $1.updatedAt }
        } catch let failure as ProjectsNotAllReadError {
            projects = failure.read.sorted { $0.updatedAt > $1.updatedAt }
            throw failure
        }
    }

    /// The project with the given identifier. `nil` for no identifier, and for one whose project has been deleted.
    public func project(for id: Project.ID?) -> Project? {
        guard let id else {
            return nil
        }
        return projects.first { $0.id == id }
    }

    /// Puts a new or changed project at the top of the list and writes it to disk.
    ///
    /// It is stamped as changed now, which is also when the list says it last changed. If the write fails the list
    /// goes back to what is on disk, and the error is passed on. A change still being made, such as a copy from
    /// another device being written, is finished first, and this one is then made to what it left.
    ///
    /// - Parameter added: The reference files that are new to the project, with their texts. Each text is written
    ///   to its own file before the project that lists it is, and the texts of files the project no longer lists
    ///   are removed only after, so that a save stopped part-way never leaves a file listed without its text.
    public func save(_ project: Project, adding added: [AttachedDocument] = []) async throws {
        try await changes.run { [self] in
            let previous = self.project(for: project.id)
            let project = project.updating(updatedAt: SyncClock.stamp(now: clock(), after: previous?.updatedAt))
            try await write(added, for: project.id)
            try await provider.write(project, into: \.projects, of: self) { others, item in [item] + others }
            onLocalChange?(.changed(.project(project.id)))
            await documentsChanged(from: previous, to: project)
        }
    }

    /// Removes every project from the list and from disk, as when the user erases everything on the device.
    /// Sync is not told: erasing this device deletes nothing anywhere else.
    /// If that cannot be done the list is read again from what is left on disk, and the error is passed on.
    public func deleteAll() async throws {
        try await changes.run { [self] in
            let removed = projects.flatMap(\.documents).map(\.id)
            try await provider.removeAll(from: \.projects, of: self) { try await self.load() }
            try await documents.deleteAll()
            onDocumentsChange?(removed)
        }
    }

    /// Removes a project from the list and from disk. If it cannot be removed from disk it stays in the list.
    ///
    /// The project's chats are not touched here; `ProjectInteractor` lets them go first.
    public func delete(_ id: Project.ID) async throws {
        try await changes.run { [self] in
            guard let removed = try await provider.remove(id, from: \.projects, of: self) else {
                return
            }
            onLocalChange?(.deleted(.project(id), at: SyncClock.stamp(now: clock(), after: removed.updatedAt)))
            await documentsChanged(from: removed, to: nil)
        }
    }

    private func write(_ files: [AttachedDocument], for id: Project.ID) async throws {
        for file in files {
            try await documents.save(file.text, id, file.id)
        }
    }

    /// Removes the texts of the files a project no longer lists, or of all its files when the project has gone,
    /// and tells whoever reads the files. A text that cannot be removed is logged: it is listed nowhere, and goes
    /// with the project or when everything is erased.
    private func documentsChanged(from previous: Project?, to project: Project?) async {
        guard previous?.documents != project?.documents else {
            return
        }
        let kept = Set((project?.documents ?? []).map(\.id))
        let removed = (previous?.documents ?? []).map(\.id).filter { !kept.contains($0) }
        do {
            if let project, !removed.isEmpty {
                try await documents.delete(project.id, removed)
            } else if project == nil, let previous {
                try await documents.deleteProject(previous.id)
            }
        } catch {
            Logger(for: ProjectStore.self).error("The texts of removed files could not be removed: \(error.localizedDescription, privacy: .public)")
        }
        onDocumentsChange?(removed)
    }

    // MARK: From another device

    /// Puts a project from another device in the list, in its place by date, replacing any copy held. It is
    /// written as it came, stamp included, and sync is not told.
    ///
    /// - Parameter files: Every reference file of the project with its text, as it came. The texts are written
    ///   before the project that lists them is; one whose record is what it was, and whose text is kept whole
    ///   (`wholeText`), is not written again, so that a file listed without its text, or with a text cut short,
    ///   is repaired by the next copy.
    public func applyRemote(_ project: Project, files: [AttachedDocument] = []) async throws {
        try await changes.run { [self] in
            let previous = self.project(for: project.id)
            // A file is as it was only if its text is really there: one listed without its text is written afresh.
            var unchanged: Set<AttachedDocument.ID> = []
            for document in previous?.documents ?? [] where project.documents.contains(document) {
                if await wholeText(of: document, in: project.id) != nil {
                    unchanged.insert(document.id)
                }
            }
            try await write(files.filter { !unchanged.contains($0.id) }, for: project.id)
            try await provider.save(project)
            projects.removeAll { $0.id == project.id }
            projects.insert(project, at: projects.firstIndex { $0.updatedAt < project.updatedAt } ?? projects.count)
            await documentsChanged(from: previous, to: project)
        }
    }

    /// Removes a project another device deleted. Its chats are let go by `ConversationStore.releaseRemote(from:)`.
    public func deleteRemote(_ id: Project.ID) async throws {
        try await changes.run { [self] in
            guard let removed = project(for: id) else {
                return
            }
            try await provider.delete(id)
            projects.removeAll { $0.id == id }
            await documentsChanged(from: removed, to: nil)
        }
    }
}
