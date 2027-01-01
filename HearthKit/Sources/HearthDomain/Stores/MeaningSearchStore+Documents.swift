import Foundation
import HearthCore

// The projects' reference files in the search by meaning: reading them into the index of passages under the same
// rule as the chats, showing how the reading of each stands, and finding the passages nearest a question.
public extension MeaningSearchStore {
    /// The projects' reference files, as the reading of them and the finding of passages need them.
    struct Documents: Sendable {
        /// The files to read: those of every project whose files are too long to give a model whole, the files
        /// of the project changed last first.
        let wanted: @MainActor @Sendable () -> [ProjectDocument]
        /// The text of a file as it is kept now; `nil` for one that has gone.
        let text: @Sendable (AttachedDocument.ID) async -> String?

        public init(
            wanted: @escaping @MainActor @Sendable () -> [ProjectDocument] = { [] },
            text: @escaping @Sendable (AttachedDocument.ID) async -> String? = { _ in nil }
        ) {
            self.wanted = wanted
            self.text = text
        }

        /// The files of the given store's projects.
        public init(of store: ProjectStore) {
            self.init(
                wanted: { [weak store] in
                    (store?.projects ?? []).filter(\.isSearchedByPassage).flatMap(\.documents).filter { $0.characterCount > 0 }
                },
                text: { [weak store] in await store?.text(of: $0) }
            )
        }
    }

    /// Whether the files of projects are read and searched by meaning at this moment: it is switched on, with a
    /// server and a model of its own to read with, and nothing has been erased.
    var isReadingDocuments: Bool {
        target != nil && !isErased
    }

    // MARK: Finding and forgetting

    /// The passages of a project's reference files nearest in meaning to the question, nearest first, as many as
    /// the prompt's allowance holds; `nil` when searching by meaning is off, the files are short enough to give
    /// whole, they are not all read yet, the server does not answer in time, or the chat server's address is not
    /// the one last acted on, when the question is not sent to it. The caller then chooses by words.
    func passages(of project: Project, for question: String) async -> [DocumentPassage]? {
        guard let target, isAddressSettled, !isErased, project.isSearchedByPassage else {
            return nil
        }
        return await interactor.nearestPassages(
            to: question,
            in: project.documents.filter { $0.characterCount > 0 },
            target: target,
            allowance: PromptBuilder.maximumProjectDocumentsLength,
            loadText: documents.text
        )
    }

    /// Reference files were added, replaced or removed: what was read of those removed is let go of, whatever the
    /// setting, and what is new is read.
    func documentsChanged(removed: [AttachedDocument.ID]) {
        removed.forEach { documentProgress[$0] = nil }
        Task { [interactor] in
            await interactor.forgetDocuments(removed)
        }
        refresh()
    }
}

extension MeaningSearchStore {
    /// Reads the reference files that are not read yet, under the same rule for waiting as the chats. Until the
    /// saved projects have been read (`projectsLoaded`) nothing is read and nothing let go of: there look to be
    /// no files then, and every passage read before would go.
    func readDocuments(target: MeaningSearchInteractor.Target) async -> MeaningSearchInteractor.PassEndKind {
        guard hasProjects else {
            return .finished
        }
        let wanted = documents.wanted()
        documentProgress = documentProgress.filter { entry in wanted.contains { $0.id == entry.key } }
        let hooks = MeaningSearchInteractor.DocumentHooks(
            isPaused: { [weak self] in await self?.isPaused() ?? true },
            text: documents.text,
            isWanted: { [weak self] id in await self?.isWantedDocument(id) ?? false },
            onProgress: { [weak self] id, progress in await self?.show(progress, for: id) }
        )
        return await interactor.updateDocuments(wanted, target: target, hooks: hooks)
    }

    /// Whether a file is one to read, by the projects as they are now.
    private func isWantedDocument(_ id: AttachedDocument.ID) -> Bool {
        documents.wanted().contains { $0.id == id }
    }

    /// Shows how the reading of one file stands, unless searching by meaning was switched off or everything erased
    /// meanwhile.
    private func show(_ progress: MeaningIndexProgress, for id: AttachedDocument.ID) {
        if isReadingDocuments {
            documentProgress[id] = progress
        }
    }
}
