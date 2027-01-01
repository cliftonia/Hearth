import Foundation
import HearthCore
import HearthDomain
import os

/// How the project sheet came to close.
enum ProjectOutcomeKind: Hashable {
    /// Closed with nothing kept.
    case cancelled
    /// A new project was made. `adopted` is the chat that was waiting to be put in it, if one was.
    case created(Project.ID, adopted: Conversation.ID?)
    case updated(Project.ID)
    case deleted(Project.ID)
}

/// What the project sheet tells the coordinator: that it should close, and what became of the project.
@MainActor
protocol ProjectPresenterDelegate: AnyObject {
    func projectPresenter(_ presenter: ProjectPresenter, didFinishWith outcome: ProjectOutcomeKind)
}

/// Makes a project or edits one: a draft of its name, instructions and reference files, kept only when the user
/// taps Done.
@MainActor
final class ProjectPresenter {
    let viewModel = ProjectViewModel()
    weak var delegate: (any ProjectPresenterDelegate)?

    private let projectStore: ProjectStore
    private let conversationStore: ConversationStore
    private let interactor: ProjectInteractor
    private let now: @MainActor () -> Date
    private let logger = Logger(for: ProjectPresenter.self)
    /// A chat waiting to be put in the project being made, as when "New project…" was chosen for it.
    private var adoptingID: Conversation.ID?
    /// The files added in the sheet, with their texts, which are written only when the project is saved.
    private var added: [AttachedDocument] = []
    /// The project a new one is made from, begun afresh each time the sheet opens: its identifier is the same for
    /// every attempt at saving it, so that a save tried again writes its files' texts where the first attempt
    /// did and leaves no folder behind.
    private var draft = Project()
    /// How the files stand outside the sheet: read for searching by meaning, and too large to sync. Set by the
    /// coordinator.
    var fileStatus = ProjectFileStatus()

    init(projectStore: ProjectStore, conversationStore: ConversationStore, interactor: ProjectInteractor, now: @escaping @MainActor () -> Date) {
        self.projectStore = projectStore
        self.conversationStore = conversationStore
        self.interactor = interactor
        self.now = now
    }

    // MARK: Opening

    /// Fills the draft before the sheet opens: from the given project, or empty for a new one.
    ///
    /// - Parameter adopting: A chat to put in the project once it has been made. Ignored when editing.
    func begin(editing id: Project.ID? = nil, adopting conversationID: Conversation.ID? = nil) {
        let project = projectStore.project(for: id)
        viewModel.editingID = project?.id
        viewModel.name = project?.name ?? ""
        viewModel.instructions = project?.instructions ?? ""
        viewModel.documents = project?.documents ?? []
        added = []
        draft = Project()
        viewModel.isConfirmingDelete = false
        viewModel.isShowingRefusedFiles = false
        updateSyncNotice()
        viewModel.isShowingSaveFailure = false
        viewModel.isConfirmingDiscard = false
        viewModel.original = viewModel.current
        adoptingID = project == nil ? conversationID : nil
    }

    // MARK: Reference files

    /// Adds the files that were picked, and says which of them were not added and why.
    func addDocumentsAction(_ result: DocumentLoadResult) {
        added.append(contentsOf: result.documents)
        viewModel.documents.append(contentsOf: result.records)
        viewModel.refusedFilesMessage = ProjectFileWording.notice(for: result.refusals)
        viewModel.isShowingRefusedFiles = !result.refusals.isEmpty
        updateSyncNotice()
    }

    func removeDocumentAction(_ id: AttachedDocument.ID) {
        viewModel.documents.removeAll { $0.id == id }
        added.removeAll { $0.id == id }
        updateSyncNotice()
    }

    /// The files as the sheet lists them, each with its size and how the reading of it stands. Read as the sheet
    /// is drawn, so that the rows follow the reading as it goes on.
    var fileRows: [ProjectFileRowViewConfiguration] {
        let saved = projectStore.project(for: viewModel.editingID)
        let isRead = fileStatus.isReading() && saved?.isSearchedByPassage == true
        return viewModel.documents.map { document in
            guard isRead, saved?.documents.contains(document) == true else {
                return ProjectFileRowViewConfiguration(document: document, reading: .notRead)
            }
            let reading = fileStatus.readingProgress(document.id).map(ProjectFileReadingKind.underway) ?? .waiting
            return ProjectFileRowViewConfiguration(document: document, reading: reading)
        }
    }

    /// Says so when the project will stay on this device: sync is on, and the hub refused it as too large or its
    /// files are plainly more than the hub takes.
    private func updateSyncNotice() {
        let draft = Project(documents: viewModel.documents)
        let wasRefused = viewModel.editingID.map(fileStatus.isTooLargeToSync) ?? false
        viewModel.isTooLargeToSync = fileStatus.isSyncOn() && (wasRefused || draft.isPlainlyTooLargeToSync)
    }

    // MARK: Closing

    /// Closes the sheet, asking first if anything has been changed, so that typing is never lost to a stray tap.
    func cancelAction() {
        guard !viewModel.hasChanges else {
            viewModel.isConfirmingDiscard = true
            return
        }
        delegate?.projectPresenter(self, didFinishWith: .cancelled)
    }

    /// Lets the changes go and closes the sheet, once the user has said to.
    func discardChangesAction() {
        viewModel.isConfirmingDiscard = false
        delegate?.projectPresenter(self, didFinishWith: .cancelled)
    }

    /// Keeps the draft: as a new project, or over the one being edited. A project without a name is not kept.
    func saveAction() async {
        guard viewModel.canSave else {
            return
        }
        let name = viewModel.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let instructions = viewModel.instructions.trimmingCharacters(in: .whitespacesAndNewlines)
        let existing = projectStore.project(for: viewModel.editingID)
        let documents = await documentsToSave(in: existing?.id ?? draft.id)
        let project = existing?.updating(name: name, instructions: instructions, documents: documents, updatedAt: now())
            ?? draft.updating(name: name, instructions: instructions, documents: documents)
        do {
            try await projectStore.save(project, adding: added)
        } catch {
            logger.error("Saving a project failed: \(error.localizedDescription, privacy: .public)")
            viewModel.isShowingSaveFailure = true
            return
        }
        guard existing == nil else {
            delegate?.projectPresenter(self, didFinishWith: .updated(project.id))
            return
        }
        delegate?.projectPresenter(self, didFinishWith: .created(project.id, adopted: await adopt(into: project.id)))
    }

    /// The draft's files that can be saved: those added in the sheet, whose texts are written with the project,
    /// and those whose text is kept. A file the draft still lists whose text has gone meanwhile, as when another
    /// device removed it while the sheet was open, is left out rather than saved as a file with nothing in it.
    private func documentsToSave(in projectID: Project.ID) async -> [ProjectDocument] {
        let new = Set(added.map(\.id))
        var kept: [ProjectDocument] = []
        for document in viewModel.documents {
            if new.contains(document.id) {
                kept.append(document)
            } else if await projectStore.hasText(of: document.id, in: projectID) {
                kept.append(document)
            }
        }
        if kept.count < viewModel.documents.count {
            logger.notice("Left out of a saved project: \(self.viewModel.documents.count - kept.count, privacy: .public) files without their text")
        }
        return kept
    }

    /// Deletes the project being edited. Its chats are kept and stop belonging to it.
    func deleteAction() async {
        guard let id = viewModel.editingID else {
            return
        }
        do {
            try await interactor.delete(id)
            delegate?.projectPresenter(self, didFinishWith: .deleted(id))
        } catch {
            logger.error("Deleting a project failed: \(error.localizedDescription, privacy: .public)")
            viewModel.isShowingSaveFailure = true
        }
    }

    /// Puts the waiting chat, if there is one, in the project that has just been made, and returns its identifier.
    ///
    /// The project is already saved by now, so a chat that cannot be moved is only logged: the project stands, and
    /// the chat can be added to it again.
    private func adopt(into projectID: Project.ID) async -> Conversation.ID? {
        guard let adoptingID else {
            return nil
        }
        self.adoptingID = nil
        do {
            try await conversationStore.setProject(projectID, for: adoptingID)
            return adoptingID
        } catch {
            logger.error("Adding a conversation to a new project failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }
}
