import Foundation
import HearthDomain
@testable import HearthUI
import Testing
import UIKit

/// A project's reference files in its sheet and under a reply: what each row says, what is said of a file that was
/// not added, and what a cited passage is called.
@MainActor
struct ProjectFilesTests {
    private static let beds = AttachedDocument(name: "beds.txt", text: "Four raised beds.")
    private static let book = AttachedDocument(name: "book.pdf", text: DocumentPages.text(ofPages: ["One.", "Two.", "Three."]))
    private static let long = AttachedDocument(name: "long.txt", text: String(repeating: "word ", count: 13_000))

    /// The long file's size as its row gives it, with the thousands marked as the region marks them.
    private static var longSize: String { Strings.projectFileWords(13_000) }

    /// The project sheet's presenter over stores kept in memory.
    @MainActor
    private final class Fixture {
        let projects = PresenterFixtures.projectStore()
        let conversations = PresenterFixtures.conversationStore()
        private(set) lazy var subject = ProjectPresenter(
            projectStore: projects,
            conversationStore: conversations,
            interactor: ProjectInteractor(projectStore: projects, conversationStore: conversations),
            now: { PresenterFixtures.moment }
        )

        /// A saved project holding the given files, opened in the sheet.
        func open(_ files: [AttachedDocument]) async throws -> Project {
            let project = Project(name: "Garden", documents: files.map(ProjectDocument.init(describing:)))
            try await projects.save(project, adding: files)
            subject.begin(editing: project.id)
            return project
        }
    }

    // MARK: The list

    @Test func `each file's row gives its name and its size, in pages where it has them and words where it has not`() {
        let fixture = Fixture()
        fixture.subject.begin()

        fixture.subject.addDocumentsAction(DocumentLoadResult(documents: [Self.beds, Self.book]))

        #expect(fixture.subject.fileRows.map(\.name) == ["beds.txt", "book.pdf"])
        #expect(fixture.subject.fileRows.map(\.detail) == ["3 words", "3 pages"])
        #expect(fixture.subject.viewModel.hasChanges)
        #expect(!fixture.subject.viewModel.isShowingRefusedFiles)
    }

    @Test func `saving writes the texts of the files added, and a file removed before saving is never written`() async throws {
        let fixture = Fixture()
        fixture.subject.begin()
        fixture.subject.viewModel.name = "Garden"
        fixture.subject.addDocumentsAction(DocumentLoadResult(documents: [Self.beds, Self.book]))
        fixture.subject.removeDocumentAction(Self.book.id)

        await fixture.subject.saveAction()

        let saved = try #require(fixture.projects.projects.first)
        #expect(saved.documents == [ProjectDocument(describing: Self.beds)])
        #expect(await fixture.projects.files(of: saved) == [Self.beds])
        #expect(await fixture.projects.text(of: Self.book.id) == nil)
    }

    @Test func `removing a saved file and saving takes its text away`() async throws {
        let fixture = Fixture()
        let project = try await fixture.open([Self.beds, Self.book])

        fixture.subject.removeDocumentAction(Self.beds.id)
        await fixture.subject.saveAction()

        let saved = try #require(fixture.projects.project(for: project.id))
        #expect(saved.documents.map(\.name) == ["book.pdf"])
        #expect(await fixture.projects.files(of: saved) == [Self.book])
    }

    @Test func `files that were not added are named with the reason, in plain words, and the rest are counted`() {
        let fixture = Fixture()
        fixture.subject.begin()
        let refusals = [
            FileRefusal(name: "photo.png", kind: .notText),
            FileRefusal(name: "scan.pdf", kind: .scanned),
            FileRefusal(name: "huge.txt", kind: .tooLong),
            FileRefusal(name: "blank.txt", kind: .empty),
            FileRefusal(name: "locked.pdf", kind: .unreadable),
            FileRefusal(name: "a.bin", kind: .notText),
            FileRefusal(name: "b.bin", kind: .notText)
        ]

        fixture.subject.addDocumentsAction(DocumentLoadResult(documents: [Self.beds], refusals: refusals))

        #expect(fixture.subject.viewModel.isShowingRefusedFiles)
        #expect(fixture.subject.viewModel.refusedFilesMessage == """
        “photo.png” is not a text file.
        “scan.pdf” is a scanned PDF with no text to read.
        “huge.txt” is too long. A file can hold up to 5 million characters of text.
        “blank.txt” has no text in it.
        “locked.pdf” could not be read.
        And 2 more.
        """)
        #expect(fixture.subject.fileRows.map(\.name) == ["beds.txt"])
    }

    // MARK: Reading for search by meaning

    @Test func `a saved file of a long project says how its reading stands, and one just added says nothing yet`() async throws {
        let fixture = Fixture()
        _ = try await fixture.open([Self.long, Self.book])
        var progress: [AttachedDocument.ID: MeaningIndexProgress] = [:]
        fixture.subject.fileStatus = ProjectFileStatus(isReading: { true }, readingProgress: { progress[$0] })

        #expect(fixture.subject.fileRows.map(\.detail) == ["\(Self.longSize) · Waiting to be read", "3 pages · Waiting to be read"])

        progress[Self.long.id] = MeaningIndexProgress(read: 20, total: 55)
        progress[Self.book.id] = MeaningIndexProgress(read: 1, total: 1)
        fixture.subject.addDocumentsAction(DocumentLoadResult(documents: [Self.beds]))

        #expect(fixture.subject.fileRows.map(\.detail) == ["\(Self.longSize) · Reading… 20 of 55 passages", "3 pages · Ready", "3 words"])
    }

    @Test func `nothing is said of reading while search by meaning is off, or of files short enough to give whole`() async throws {
        let off = Fixture()
        _ = try await off.open([Self.long])
        let short = Fixture()
        _ = try await short.open([Self.beds])
        short.subject.fileStatus = ProjectFileStatus(isReading: { true }, readingProgress: { _ in MeaningIndexProgress(read: 1, total: 1) })

        #expect(off.subject.fileRows.map(\.detail) == [Self.longSize])
        #expect(short.subject.fileRows.map(\.detail) == ["3 words"])
    }

    // MARK: Too large to sync

    @Test func `a project the hub refused as too large says it stays on this device, while sync is on`() async throws {
        let fixture = Fixture()
        let project = try await fixture.open([Self.beds])
        #expect(!fixture.subject.viewModel.isTooLargeToSync)

        fixture.subject.fileStatus = ProjectFileStatus(isSyncOn: { true }, isTooLargeToSync: { $0 == project.id })
        fixture.subject.begin(editing: project.id)
        #expect(fixture.subject.viewModel.isTooLargeToSync)

        fixture.subject.fileStatus = ProjectFileStatus(isSyncOn: { false }, isTooLargeToSync: { _ in true })
        fixture.subject.begin(editing: project.id)
        #expect(!fixture.subject.viewModel.isTooLargeToSync)
    }

    @Test func `files plainly more than the hub takes say so before the hub is ever asked`() async throws {
        let fixture = Fixture()
        fixture.subject.fileStatus = ProjectFileStatus(isSyncOn: { true })
        // Records that say how long their texts are, without the texts: five books of four and a half million
        // characters, of which four are within what the hub takes and the fifth is over it.
        let books = (1...5).map { number in
            let id = AttachedDocument.ID(UUID())
            return ProjectDocument(id: id, name: "book \(number).txt", characterCount: 4_500_000, wordCount: 800_000, pageCount: nil, fingerprint: 1)
        }
        let project = Project(name: "Library", documents: Array(books.prefix(4)))
        try await fixture.projects.save(project)

        fixture.subject.begin(editing: project.id)
        #expect(!fixture.subject.viewModel.isTooLargeToSync)

        try await fixture.projects.save(project.updating(documents: books))
        fixture.subject.begin(editing: project.id)
        #expect(fixture.subject.viewModel.isTooLargeToSync)

        fixture.subject.removeDocumentAction(books[0].id)
        #expect(!fixture.subject.viewModel.isTooLargeToSync)
    }

    // MARK: Under a reply

    @Test func `a cited passage is listed by its file and its page, or its place where the file has no pages`() {
        let paged = DocumentSource(number: 2, documentID: Self.book.id, name: "book.pdf", page: 12, ordinal: 40, excerpt: "Slugs.")
        let plain = DocumentSource(number: 3, documentID: Self.beds.id, name: "beds.txt", page: nil, ordinal: 3, excerpt: "Beds.")

        let listed = FileSourceViewConfiguration.list(from: [paged, plain])

        #expect(listed.map(\.title) == ["book.pdf, p. 12", "beds.txt, passage 3"])
        #expect(listed.map(\.label) == ["Passage 2: book.pdf, p. 12", "Passage 3: beds.txt, passage 3"])
        #expect(listed.map(\.id) == [2, 3])
        #expect(DocumentSourceWording.app.heading == "From your files")
        #expect(DocumentSourceWording.app.place(paged) == "p. 12")
    }

    @Test func `a cited passage is read from the file as it is kept, and a file that has gone is told from a passage that has moved`() async throws {
        let fixture = Fixture()
        let project = try await fixture.open([Self.long])
        let passage = try #require(DocumentPassage.all(of: Self.long).dropFirst(3).first)
        let source = DocumentSource(number: 1, passage: passage)
        let reader = CitedPassageReader.live(projects: fixture.projects)

        #expect(await reader.read(source) == .whole(passage.text.trimmingCharacters(in: .whitespacesAndNewlines)))

        // Words the file does not have at that place, as when it was changed since or the reply was written on a
        // device that cuts the text elsewhere: the file is there, and the sheet does not say that it has gone.
        let moved = DocumentSource(
            number: 1, documentID: source.documentID, name: source.name, page: source.page, ordinal: source.ordinal, excerpt: "Other words entirely."
        )
        #expect(await reader.read(moved) == .elsewhere)
        #expect(FileSourceViewConfiguration.note(for: .elsewhere) == "This passage was not found in the file as it is now. This is how it began.")

        try await fixture.projects.delete(project.id)
        #expect(await reader.read(source) == .fileGone)
        #expect(FileSourceViewConfiguration.note(for: .fileGone) == "This file is no longer in the project. This is how the passage began.")
        #expect(FileSourceViewConfiguration.note(for: .whole("Beds.")) == nil)
    }
}
