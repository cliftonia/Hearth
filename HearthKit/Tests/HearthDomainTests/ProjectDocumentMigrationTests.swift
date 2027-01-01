import Foundation
import HearthData
@testable import HearthDomain
import Testing

/// Moving the texts of reference files out of the projects that were saved holding them: every text ends up in a
/// file of its own, nothing is taken from a project before it is safe elsewhere, and doing it again changes nothing.
struct ProjectDocumentMigrationTests {
    /// What a disk that cannot be written to throws.
    private struct DiskFull: Error {}

    private static let projectID = UUID()
    private static let bedsID = UUID()
    private static let bookID = UUID()
    private static let book = "Page one.\u{0C}\nPage two.\u{0C}"

    /// A project as the app saved it while a project still held its files' texts.
    private static let embedded = Data("""
    {"id":"\(projectID.uuidString)","name":"Garden","instructions":"Answer in metric.","createdAt":100,"updatedAt":200,
     "documents":[{"id":"\(bedsID.uuidString)","name":"beds.txt","text":"Four raised beds."},
                  {"id":"\(bookID.uuidString)","name":"book.pdf","text":"Page one.\\u000c\\nPage two.\\u000c"}]}
    """.utf8)

    /// A device's disk: the projects' folder and the folder of texts, both made afresh and removed after.
    private final class Disk: Sendable {
        let root = FileManager.default.temporaryDirectory.appending(path: "hearth-migration-\(UUID().uuidString)", directoryHint: .isDirectory)
        var projects: FileStoreService { FileStoreService(directoryURL: root.appending(path: "Projects", directoryHint: .isDirectory)) }
        var textsURL: URL { root.appending(path: "ProjectDocuments", directoryHint: .isDirectory) }
        var documents: ProjectDocumentProvider { .live(directoryURL: textsURL) }
        var provider: ProjectDataProvider { .live(service: projects, documents: documents) }

        init() async throws {
            try await projects.save(ProjectDocumentMigrationTests.embedded, name: "\(ProjectDocumentMigrationTests.projectID.uuidString).json")
        }

        deinit {
            try? FileManager.default.removeItem(at: root)
        }

        /// The project's file as it is on disk now.
        func savedProject() async throws -> String {
            String(decoding: try #require(try await projects.loadAll().first), as: UTF8.self)
        }
    }

    private var projectID: Project.ID { Project.ID(Self.projectID) }
    private var bedsID: AttachedDocument.ID { AttachedDocument.ID(Self.bedsID) }
    private var bookID: AttachedDocument.ID { AttachedDocument.ID(Self.bookID) }

    @Test func `a project saved with its files' texts has each moved to a file of its own, and keeps what it knows of them`() async throws {
        let disk = try await Disk()

        let projects = try await disk.provider.loadAll()

        let project = try #require(projects.first)
        #expect(projects.count == 1)
        #expect(project.id == projectID && project.name == "Garden" && project.instructions == "Answer in metric.")
        #expect(project.updatedAt == Date(timeIntervalSinceReferenceDate: 200))
        #expect(project.documents.map(\.name) == ["beds.txt", "book.pdf"])
        #expect(project.documents.map(\.characterCount) == [17, Self.book.count])
        #expect(project.documents.map(\.wordCount) == [3, 4])
        #expect(project.documents.map(\.pageCount) == [nil, 2])
        #expect(project.documents.map(\.fingerprint) == [MeaningVector.fingerprint("Four raised beds."), MeaningVector.fingerprint(Self.book)])
        #expect(await disk.documents.load(projectID, bedsID) == "Four raised beds.")
        #expect(await disk.documents.load(projectID, bookID) == Self.book)
        // The texts are where the layout says, and the project's own file no longer holds them.
        let path = disk.textsURL.appending(path: Self.projectID.uuidString).appending(path: "\(Self.bedsID.uuidString).txt")
        #expect(try String(contentsOf: path, encoding: .utf8) == "Four raised beds.")
        #expect(try await !disk.savedProject().contains("Four raised beds."))
    }

    @Test func `moving them again changes nothing`() async throws {
        let disk = try await Disk()
        let first = try await disk.provider.loadAll()
        let saved = try await disk.savedProject()
        // A text changed since would be put back to what the project once held, were the move made twice.
        try await disk.documents.save("Five raised beds.", projectID, bedsID)

        let second = try await disk.provider.loadAll()

        #expect(second == first)
        #expect(try await disk.savedProject() == saved)
        #expect(await disk.documents.load(projectID, bedsID) == "Five raised beds.")
    }

    @Test func `stopped part-way, the project still holds every text, and the next launch finishes the move`() async throws {
        let disk = try await Disk()
        let texts = disk.documents
        let writeCount = Box(0)
        // The disk fills after the first text is written.
        let failing = ProjectDocumentProvider(
            load: texts.load,
            save: { text, project, id in
                guard writeCount.value == 0 else {
                    throw DiskFull()
                }
                writeCount.value += 1
                try await texts.save(text, project, id)
            },
            delete: texts.delete, deleteProject: texts.deleteProject, deleteAll: texts.deleteAll
        )

        // Nothing is shown of a project half moved, the reading is said not to be whole, and nothing was taken
        // out of the project.
        let interrupted = await #expect(throws: ProjectsNotAllReadError.self) {
            try await ProjectDataProvider.live(service: disk.projects, documents: failing).loadAll()
        }
        #expect(interrupted?.read.isEmpty == true)
        #expect(try await disk.projects.loadAll() == [Self.embedded])
        #expect(await texts.load(projectID, bookID) == nil)

        let resumed = try await disk.provider.loadAll()

        #expect(resumed.first?.documents.count == 2)
        #expect(await texts.load(projectID, bedsID) == "Four raised beds.")
        #expect(await texts.load(projectID, bookID) == Self.book)
        #expect(try await !disk.savedProject().contains("Page one."))
    }

    @Test func `stopped after the texts were written and before the project was saved, nothing is lost`() async throws {
        let disk = try await Disk()
        let migration = ProjectDocumentMigration(saveText: disk.documents.save, saveProject: { _ in throw DiskFull() })

        await #expect(throws: ProjectsNotAllReadError.self) { try await migration.projects(in: [Self.embedded]) }
        #expect(try await disk.projects.loadAll() == [Self.embedded])

        #expect(try await disk.provider.loadAll().first?.documents.count == 2)
        #expect(await disk.documents.load(projectID, bookID) == Self.book)
    }

    @Test func `a project with no files, and one already moved, are read as they are without a write`() async throws {
        let writes = Box(0)
        let migration = ProjectDocumentMigration(saveText: { _, _, _ in writes.value += 1 }, saveProject: { _ in writes.value += 1 })
        let moved = Project.holding([AttachedDocument(name: "beds.txt", text: "Four raised beds.")])
        let files = [try JSONEncoder().encode(Project(name: "Empty")), try JSONEncoder().encode(moved), Data("not a project".utf8)]

        let projects = try await migration.projects(in: files)

        #expect(projects.map(\.name) == ["Empty", "Garden"])
        #expect(projects.last == moved)
        #expect(writes.value == 0)
    }

    @Test func `the texts of a project go with it, and all of them when everything is erased`() async throws {
        let disk = try await Disk()
        _ = try await disk.provider.loadAll()
        let other = Project.ID(UUID())
        try await disk.documents.save("Sandy loam.", other, bedsID)

        try await disk.documents.delete(projectID, [bedsID])
        #expect(await disk.documents.load(projectID, bedsID) == nil)
        #expect(await disk.documents.load(projectID, bookID) == Self.book)

        try await disk.documents.deleteProject(projectID)
        #expect(await disk.documents.load(projectID, bookID) == nil)
        #expect(await disk.documents.load(other, bedsID) == "Sandy loam.")

        try await disk.documents.deleteAll()
        #expect(await disk.documents.load(other, bedsID) == nil)
    }

    @Test func `a project whose files could not be moved leaves the others listed, and the store says its list is not whole`() async throws {
        let disk = try await Disk()
        let garden = Project(name: "Garden")
        try await disk.projects.save(try JSONEncoder().encode(garden), name: "\(garden.id.rawValue.uuidString).json")
        let unmovable = ProjectDocumentProvider(
            load: disk.documents.load, save: { _, _, _ in throw DiskFull() },
            delete: disk.documents.delete, deleteProject: disk.documents.deleteProject, deleteAll: disk.documents.deleteAll
        )
        let subject = await ProjectStore(provider: .live(service: disk.projects, documents: unmovable), documents: unmovable)

        await #expect(throws: ProjectsNotAllReadError.self) { try await subject.load() }

        // The project that was read is shown; the other is still on disk, texts and all, for the next launch.
        #expect(await subject.projects == [garden])
        #expect(try await disk.projects.loadAll().contains(Self.embedded))

        // With room on the disk again, the next reading is whole.
        let whole = await ProjectStore(provider: disk.provider, documents: disk.documents)
        try await whole.load()
        #expect(await whole.projects.count == 2)
    }
}
