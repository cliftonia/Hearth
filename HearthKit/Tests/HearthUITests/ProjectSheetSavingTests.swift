import Foundation
import HearthDomain
@testable import HearthUI
import os
import Testing

/// Saving from the project sheet when something went wrong on the way: a file whose text has gone since the sheet
/// opened, and a save that failed and is tried again.
@MainActor
struct ProjectSheetSavingTests {
    private static let beds = AttachedDocument(name: "beds.txt", text: "Four raised beds.")
    private static let book = AttachedDocument(name: "book.pdf", text: DocumentPages.text(ofPages: ["One.", "Two.", "Three."]))
    private static let soil = AttachedDocument(name: "soil.txt", text: "Sandy loam.")

    private func presenter(over projects: ProjectStore) -> ProjectPresenter {
        let conversations = PresenterFixtures.conversationStore()
        return ProjectPresenter(
            projectStore: projects,
            conversationStore: conversations,
            interactor: ProjectInteractor(projectStore: projects, conversationStore: conversations),
            now: { PresenterFixtures.moment }
        )
    }

    @Test func `a file whose text went while the sheet was open is not saved as a file with nothing in it`() async throws {
        let projects = PresenterFixtures.projectStore()
        let subject = presenter(over: projects)
        let project = Project(name: "Garden", documents: [Self.beds, Self.book].map(ProjectDocument.init(describing:)))
        try await projects.save(project, adding: [Self.beds, Self.book])
        subject.begin(editing: project.id)
        // Another device removed a file, and sync took that in, text and all, while the sheet still lists it.
        let remote = project.updating(documents: [ProjectDocument(describing: Self.book)], updatedAt: PresenterFixtures.moment.addingTimeInterval(60))
        try await projects.applyRemote(remote, files: [Self.book])
        #expect(subject.viewModel.documents.map(\.name) == ["beds.txt", "book.pdf"])

        subject.addDocumentsAction(DocumentLoadResult(documents: [Self.soil]))
        await subject.saveAction()

        let saved = try #require(projects.project(for: project.id))
        #expect(saved.documents.map(\.name) == ["book.pdf", "soil.txt"])
        #expect(await projects.files(of: saved) == [Self.book, Self.soil])
    }

    @Test func `a new project whose save failed is saved under the same identifier when tried again`() async throws {
        let attempts = OSAllocatedUnfairLock(initialState: 0)
        let folders = OSAllocatedUnfairLock(initialState: [Project.ID]())
        let memory = ProjectDocumentProvider.inMemory()
        let documents = ProjectDocumentProvider(
            load: memory.load,
            save: { text, projectID, id in
                folders.withLock { $0.append(projectID) }
                try await memory.save(text, projectID, id)
            },
            delete: memory.delete,
            deleteProject: memory.deleteProject,
            deleteAll: memory.deleteAll
        )
        let provider = ProjectDataProvider(
            loadAll: { [] },
            save: { _ in
                // The first write fails, as on a full disk.
                let attempt = attempts.withLock { count in
                    count += 1
                    return count
                }
                if attempt == 1 {
                    throw CocoaError(.fileWriteOutOfSpace)
                }
            },
            delete: { _ in },
            deleteAll: {}
        )
        let projects = ProjectStore(provider: provider, documents: documents)
        let subject = presenter(over: projects)
        subject.begin()
        subject.viewModel.name = "Garden"
        subject.addDocumentsAction(DocumentLoadResult(documents: [Self.beds]))

        await subject.saveAction()
        #expect(subject.viewModel.isShowingSaveFailure && projects.projects.isEmpty)
        await subject.saveAction()

        let saved = try #require(projects.projects.first)
        #expect(folders.withLock { $0 } == [saved.id, saved.id])
        #expect(await projects.files(of: saved) == [Self.beds])
    }
}
