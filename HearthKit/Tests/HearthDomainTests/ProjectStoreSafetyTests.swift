import Foundation
@testable import HearthDomain
import Testing

/// What keeps a project's files safe: a text that is not whole is never taken for the file's, and the store's
/// changes are made one at a time, so a copy from another device cannot finish across an edit made here.
@MainActor
struct ProjectStoreSafetyTests {
    private static let beds = AttachedDocument(name: "beds.txt", text: "Four raised beds.")
    private static let soil = AttachedDocument(name: "soil.txt", text: "Sandy loam, well drained.")

    /// A store over nothing saved, keeping its texts in the given place.
    private func makeTestSubject(
        documents: ProjectDocumentProvider = .inMemory(),
        saveProject: @escaping @Sendable (Project) async throws -> Void = { _ in }
    ) -> ProjectStore {
        ProjectStore(provider: ProjectDataProvider(loadAll: { [] }, save: saveProject, delete: { _ in }, deleteAll: {}), documents: documents)
    }

    // MARK: Texts that are not whole

    @Test(arguments: ["", "Four raised"])
    func `a text emptied or cut short on disk is not the file's: the project is not sent, and a chat is given the whole files`(left: String) async throws {
        let documents = ProjectDocumentProvider.inMemory()
        let subject = makeTestSubject(documents: documents)
        let project = Project.holding([Self.beds, Self.soil])
        try await subject.save(project, adding: [Self.beds, Self.soil])
        #expect(await subject.files(of: project) == [Self.beds, Self.soil])

        // As the power going while the text was written can leave it.
        try await documents.save(left, project.id, Self.beds.id)

        #expect(await subject.files(of: project) == nil)
        #expect(await subject.readableFiles(of: project) == [Self.soil])
        #expect(await subject.text(of: Self.beds.id) == nil)
        #expect(await subject.citedPassage(for: DocumentSource(number: 1, passage: DocumentPassage.all(of: Self.beds)[0])) == .fileGone)
        #expect(await subject.text(of: Self.soil.id) == Self.soil.text)
    }

    @Test func `a text that is not whole is written afresh by the next copy from another device, though its record did not change`() async throws {
        let documents = ProjectDocumentProvider.inMemory()
        let subject = makeTestSubject(documents: documents)
        let project = Project.holding([Self.beds])
        try await subject.save(project, adding: [Self.beds])
        try await documents.save("", project.id, Self.beds.id)

        try await subject.applyRemote(project, files: [Self.beds])

        #expect(await subject.files(of: project) == [Self.beds])
    }

    @Test func `a text whose length the system now counts otherwise is still whole by its fingerprint`() {
        let record = ProjectDocument(describing: Self.beds)
        let recounted = ProjectDocument(
            id: record.id, name: record.name, characterCount: record.characterCount + 2, wordCount: record.wordCount, pageCount: nil,
            fingerprint: record.fingerprint
        )

        #expect(ProjectStore.isWhole(Self.beds.text, for: record))
        #expect(ProjectStore.isWhole(Self.beds.text, for: recounted))
        #expect(!ProjectStore.isWhole("Four raised", for: record))
        #expect(!ProjectStore.isWhole("", for: record))
    }

    // MARK: One change at a time

    @Test(.timeLimit(.minutes(5)))
    func `an edit saved while a copy from another device is still being written is made after it, and is what is kept`() async throws {
        let disk = HeldWrites<String>()
        let texts = ProjectDocumentProvider.inMemory()
        // Every write waits to be let go, the texts' and the projects' alike.
        let documents = ProjectDocumentProvider(
            load: texts.load,
            save: { text, project, id in
                await disk.write("text")
                try await texts.save(text, project, id)
            },
            delete: texts.delete, deleteProject: texts.deleteProject, deleteAll: texts.deleteAll
        )
        let subject = makeTestSubject(documents: documents) { project in await disk.write("project " + project.name) }
        let original = Project.holding([Self.beds])
        let saving = Task { try await subject.save(original, adding: [Self.beds]) }
        await finish(2, on: disk)
        try await saving.value
        let held = try #require(subject.project(for: original.id))

        // A copy from another device that adds a file begins to be written, and waits on the new text.
        let records = [Self.beds, Self.soil].map { ProjectDocument(describing: $0) }
        let remote = Project(id: held.id, name: "From the other device", documents: records, updatedAt: held.updatedAt.addingTimeInterval(1))
        let received = Task { try await subject.applyRemote(remote, files: [Self.beds, Self.soil]) }
        await disk.waitUntilHeld(1)
        // Meanwhile the user saves a new name. Were it made across the copy, it would be written first and lost.
        let edited = Task { try await subject.save(held.updating(name: "Typed here")) }
        await settle(disk, short: 2)
        await finish(5, on: disk)
        try await received.value
        try await edited.value

        let kept = try #require(subject.project(for: original.id))
        #expect(kept.name == "Typed here")
        #expect(await disk.written == ["text", "project Garden", "text", "project From the other device", "project Typed here"])
        // Whatever the project lists has its text: none is listed without one.
        #expect(await subject.files(of: kept) != nil)
        #expect(subject.projects.count == 1)
    }

    @Test func `a deletion from another device waits for a save under way, and a failed change does not stop the next`() async throws {
        struct DiskFull: Error {}
        let failures = Box(1)
        let subject = makeTestSubject { _ in
            if failures.value > 0 {
                failures.value -= 1
                throw DiskFull()
            }
        }
        let project = Project.holding([Self.beds])

        let failed = Task { try await subject.save(project, adding: [Self.beds]) }
        let saved = Task { try await subject.save(project, adding: [Self.beds]) }
        let deleted = Task { try await subject.deleteRemote(project.id) }
        await #expect(throws: DiskFull.self) { try await failed.value }
        try await saved.value
        try await deleted.value

        #expect(subject.projects.isEmpty)
        #expect(await !subject.hasText(of: Self.beds.id, in: project.id))
    }

    /// Lets every write go, the newest held first, until the given number have reached the disk.
    private func finish(_ count: Int, on disk: HeldWrites<String>) async {
        while await disk.written.count < count {
            await disk.finishNewest()
            await Task.yield()
        }
    }
}
