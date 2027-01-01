import Foundation
@testable import HearthDomain
import Testing

/// The projects' reference files in the search by meaning as the app keeps it: read only when the files are too long
/// to give whole, shown file by file, and let go of by everything that deletes the chats' index, by removing a
/// file and by deleting its project.
@MainActor
struct DocumentPassageStoreTests {
    private typealias Harness = MeaningHarness

    private static let address = "https://server.example"
    private static let on = ServerSettings(ollamaAddress: address, isMeaningSearchEnabled: true, embeddingModel: Harness.target.model)
    private static let book = Harness.file("book.txt", passages: (1...60).map { $0 == 8 ? "A summer holiday to travel on." : "Filler \($0)." })
    private static let note = AttachedDocument(name: "note.txt", text: "A short note about the shed.")
    private static let secret = Harness.chat("Secret", ["Where should we travel in summer?"], isPrivate: true)

    /// A device with one project, searching by meaning over its files.
    @MainActor
    private final class Fixture {
        let harness = Harness()
        let settings: SettingsStore
        let conversations = ConversationStore(provider: ConversationDataProvider(
            loadAll: { [DocumentPassageStoreTests.secret] }, save: { _ in }, delete: { _ in }, deleteAll: {}
        ))
        let projects = ProjectStore(provider: ProjectDataProvider(loadAll: { [] }, save: { _ in }, delete: { _ in }, deleteAll: {}))
        let subject: MeaningSearchStore
        private(set) var project = Project(name: "Library")

        init(settings: ServerSettings, files: [AttachedDocument]) async throws {
            self.settings = SettingsStore(defaults: ServerSettings(), load: { try? JSONEncoder().encode(settings) }, save: { _ in })
            subject = MeaningSearchStore(provider: harness.provider, settingsStore: self.settings, conversationStore: conversations, sleep: { _ in })
            // Wired as the app wires them.
            subject.documents = MeaningSearchStore.Documents(of: projects)
            projects.onDocumentsChange = { [subject] in subject.documentsChanged(removed: $0) }
            try await conversations.load()
            subject.settingsLoaded()
            subject.chatsLoaded()
            subject.projectsLoaded()
            try await save(files)
            await settle()
        }

        /// Saves the project with the given files in place of those it had.
        func save(_ files: [AttachedDocument]) async throws {
            let added = files.filter { file in !project.documents.contains { $0.id == file.id } }
            project = project.updating(documents: files.map(ProjectDocument.init(describing:)))
            try await projects.save(project, adding: added)
            project = try #require(projects.project(for: project.id))
        }

        /// Waits for the reading under way, for one that followed it, and for what was let go of to be written.
        func settle() async {
            for _ in 0..<3 {
                await subject.waitForReading()
                await Task.yield()
            }
            await subject.interactor.forgetDocuments([])
        }

        func passages(for question: String) async -> [DocumentPassage]? {
            await subject.passages(of: project, for: question)
        }

        var eraseStores: EraseInteractor.Stores {
            EraseInteractor.Stores(
                conversations: conversations,
                projects: projects,
                memories: MemoryStore(provider: MemoryDataProvider(load: { [] }, save: { _ in })),
                prompts: PromptStore(provider: PromptDataProvider(load: { [] }, save: { _ in })),
                personas: PersonaStore(provider: PersonaDataProvider(load: { [] }, save: { _ in })),
                profile: ProfileStore(provider: ProfilePhotoProvider(load: { nil }, save: { _ in }, delete: {})),
                settings: settings,
                meaningSearch: subject
            )
        }
    }

    // MARK: Reading

    @Test func `the files of a project too long to give whole are read, each shown as it goes, and then searched`() async throws {
        let fixture = try await Fixture(settings: Self.on, files: [Self.book, Self.note])

        #expect(fixture.subject.documentProgress[Self.book.id] == MeaningIndexProgress(read: 60, total: 60))
        #expect(fixture.subject.documentProgress[Self.note.id] == MeaningIndexProgress(read: 1, total: 1))
        #expect(fixture.subject.isReadingDocuments)
        let found = try #require(await fixture.passages(for: "Where to travel on holiday?"))
        #expect(found.first?.ordinal == 8)
        #expect(found.first?.name == "book.txt")
    }

    @Test func `files short enough to give whole are not read at all`() async throws {
        let fixture = try await Fixture(settings: Self.on, files: [Self.note])

        #expect(fixture.harness.askedTexts.isEmpty)
        #expect(fixture.subject.documentProgress.isEmpty)
        #expect(await fixture.passages(for: "holiday") == nil)
    }

    @Test func `switched off, no file is read and no passage is found`() async throws {
        let off = ServerSettings(ollamaAddress: Self.address, embeddingModel: Harness.target.model)
        let fixture = try await Fixture(settings: off, files: [Self.book])

        #expect(fixture.harness.askedTexts.isEmpty)
        #expect(!fixture.subject.isReadingDocuments)
        #expect(await fixture.passages(for: "Where to travel on holiday?") == nil)
    }

    @Test func `a private chat is still never read, whatever is read of the files`() async throws {
        let fixture = try await Fixture(settings: Self.on, files: [Self.book])

        #expect(!fixture.harness.askedTexts.contains(Self.secret.messages[0].text))
        #expect(fixture.harness.savedIndex?.chats[Self.secret.id] == nil)
        #expect(fixture.harness.askedTexts.count == 60)
    }

    // MARK: Letting go

    @Test func `switching it off deletes the passages`() async throws {
        let fixture = try await Fixture(settings: Self.on, files: [Self.book])
        #expect(fixture.harness.savedPassages?.files.count == 1)

        try fixture.settings.update(ServerSettings(ollamaAddress: Self.address, embeddingModel: Harness.target.model))
        await fixture.subject.settingsChanged()

        #expect(fixture.harness.current.passagesFile == nil)
        #expect(fixture.subject.documentProgress.isEmpty)
        #expect(await fixture.passages(for: "Where to travel on holiday?") == nil)
    }

    @Test func `clearing deletes the passages, and they are read again while searching by meaning is on`() async throws {
        let fixture = try await Fixture(settings: Self.on, files: [Self.book])

        await fixture.subject.clear()
        #expect(fixture.harness.current.deleteCount == 1)
        await fixture.settle()

        #expect(fixture.harness.askedTexts.count == 120)
        #expect(fixture.harness.savedPassages?.files.count == 1)
    }

    @Test func `another model reads the files anew`() async throws {
        let fixture = try await Fixture(settings: Self.on, files: [Self.book])

        try fixture.settings.update(ServerSettings(ollamaAddress: Self.address, isMeaningSearchEnabled: true, embeddingModel: "another-embedder"))
        await fixture.subject.settingsChanged()
        await fixture.settle()

        #expect(fixture.harness.savedPassages?.model == "another-embedder")
        #expect(fixture.harness.current.models.filter { $0 == "another-embedder" }.count == 4)
    }

    @Test func `erasing everything deletes the passages and the files' texts, and nothing is read after`() async throws {
        let fixture = try await Fixture(settings: Self.on, files: [Self.book])

        try await EraseInteractor(stores: fixture.eraseStores).eraseAll()
        await fixture.settle()

        #expect(fixture.harness.current.passagesFile == nil)
        #expect(fixture.subject.documentProgress.isEmpty)
        #expect(await fixture.projects.text(of: Self.book.id) == nil)
        #expect(await fixture.projects.documents.load(fixture.project.id, Self.book.id) == nil)
        #expect(fixture.harness.askedTexts.count == 60)
    }

    @Test func `removing a file from its project lets go of its passages and its text`() async throws {
        let other = Harness.file("other.txt", passages: (1...60).map { "Travel \($0)." })
        let fixture = try await Fixture(settings: Self.on, files: [Self.book, other])
        #expect(fixture.harness.savedPassages?.files.count == 2)

        try await fixture.save([other])
        await fixture.settle()

        #expect(fixture.harness.savedPassages?.files.keys.map { $0 } == [other.id])
        #expect(fixture.subject.documentProgress[Self.book.id] == nil)
        #expect(await fixture.projects.documents.load(fixture.project.id, Self.book.id) == nil)
        #expect(await fixture.projects.documents.load(fixture.project.id, other.id) == other.text)
    }

    @Test func `deleting a project lets go of its passages and its files' texts`() async throws {
        let fixture = try await Fixture(settings: Self.on, files: [Self.book])

        try await fixture.projects.delete(fixture.project.id)
        await fixture.settle()

        #expect(fixture.harness.savedPassages?.files.isEmpty == true)
        #expect(fixture.subject.documentProgress.isEmpty)
        #expect(await fixture.projects.documents.load(fixture.project.id, Self.book.id) == nil)
    }
}
