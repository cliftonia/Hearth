import Foundation
@testable import HearthDomain
import Testing

/// Reading reference files into the index of passages and finding the passages nearest a question, with a made-up
/// server that needs no network.
struct DocumentPassageSearchTests {
    private typealias Harness = MeaningHarness

    private static let allowance = PromptBuilder.maximumProjectDocumentsLength
    /// A book of sixty passages about nothing, but for one about travel and one about money.
    private static let book = Harness.file("book.txt", passages: (1...60).map { number in
        [8: "A summer holiday to travel on.", 21: "The tax invoice and the budget."][number] ?? "Filler \(number)."
    })

    /// The files as a device keeps them: their texts by identifier, and what their projects say of them.
    private struct Library: Sendable {
        let texts: [AttachedDocument.ID: String]
        let documents: [ProjectDocument]

        init(_ files: [AttachedDocument]) {
            texts = Dictionary(uniqueKeysWithValues: files.map { ($0.id, $0.text) })
            documents = files.map(ProjectDocument.init(describing:))
        }

        func hooks(told: Box<[MeaningIndexProgress]> = Box([]), isPaused: Box<Bool> = Box(false)) -> MeaningSearchInteractor.DocumentHooks {
            MeaningSearchInteractor.DocumentHooks(
                isPaused: { isPaused.value },
                text: { texts[$0] },
                onProgress: { _, progress in told.update { $0.append(progress) } }
            )
        }
    }

    private func nearest(_ question: String, in library: Library, with subject: MeaningSearchInteractor) async -> [DocumentPassage]? {
        await subject.nearestPassages(to: question, in: library.documents, target: Harness.target, allowance: Self.allowance) { library.texts[$0] }
    }

    // MARK: Reading

    @Test func `a file is read passage by passage, how far is told, and one that has not changed is not read again`() async {
        let harness = Harness()
        let subject = MeaningSearchInteractor(provider: harness.provider)
        let library = Library([Self.book])
        let told = Box<[MeaningIndexProgress]>([])

        #expect(await subject.updateDocuments(library.documents, target: Harness.target, hooks: library.hooks(told: told)) == .finished)

        #expect(harness.askedTexts.count == 60)
        #expect(harness.current.asked.map(\.count) == [16, 16, 16, 12])
        #expect(told.value.last == MeaningIndexProgress(read: 60, total: 60))
        #expect(told.value.map(\.read) == [16, 32, 48, 60])
        let saved = try? #require(harness.savedPassages)
        #expect(saved?.isWhole(Self.book.id, fingerprint: library.documents[0].fingerprint) == true)
        #expect(saved?.model == Harness.target.model)

        #expect(await subject.updateDocuments(library.documents, target: Harness.target, hooks: library.hooks()) == .finished)
        #expect(harness.askedTexts.count == 60)
    }

    @Test func `no chat's words and no file's name are in the file of passages`() async throws {
        let harness = Harness()
        let subject = MeaningSearchInteractor(provider: harness.provider)
        let library = Library([Self.book])

        await subject.updateDocuments(library.documents, target: Harness.target, hooks: library.hooks())

        let file = try #require(harness.current.passagesFile)
        #expect(file.prefix(4) == Data("HPI2".utf8))
        #expect(file.range(of: Data("holiday".utf8)) == nil)
        #expect(file.range(of: Data("book".utf8)) == nil)
    }

    @Test func `a reading broken off is taken up where it stopped by the next, from what was written`() async {
        let harness = Harness()
        let library = Library([Self.book])
        let isPaused = Box(false)
        let told = Box<[MeaningIndexProgress]>([])
        let first = MeaningSearchInteractor(provider: harness.provider)
        // It is asked to wait once the first request is answered.
        let hooks = MeaningSearchInteractor.DocumentHooks(
            isPaused: { isPaused.value },
            text: { library.texts[$0] },
            onProgress: { _, _ in isPaused.value = true }
        )

        #expect(await first.updateDocuments(library.documents, target: Harness.target, hooks: hooks) == .paused)
        #expect(harness.askedTexts.count == 16)
        #expect(harness.savedPassages?.readCount(of: Self.book.id, fingerprint: library.documents[0].fingerprint) == 16)

        // Another launch: a new interactor over the same file.
        let second = MeaningSearchInteractor(provider: harness.provider)
        #expect(await second.updateDocuments(library.documents, target: Harness.target, hooks: library.hooks(told: told)) == .finished)
        #expect(harness.askedTexts.count == 60)
        #expect(told.value.first == MeaningIndexProgress(read: 16, total: 60))
    }

    @Test func `a file whose text changed is read again, and one no longer wanted is let go of`() async {
        let harness = Harness()
        let subject = MeaningSearchInteractor(provider: harness.provider)
        let old = Library([Self.book])
        await subject.updateDocuments(old.documents, target: Harness.target, hooks: old.hooks())

        let changed = AttachedDocument(id: Self.book.id, name: Self.book.name, text: Self.book.text + "\nOne more line.")
        let new = Library([changed])
        await subject.updateDocuments(new.documents, target: Harness.target, hooks: new.hooks())
        #expect(harness.askedTexts.count == 60 + 61)

        await subject.updateDocuments([], target: Harness.target, hooks: new.hooks())
        #expect(harness.savedPassages?.files.isEmpty == true)
    }

    @Test func `forgetting a file takes it out of the index and its file`() async {
        let harness = Harness()
        let subject = MeaningSearchInteractor(provider: harness.provider)
        let other = Harness.file("other.txt", passages: ["A holiday."])
        let library = Library([Self.book, other])
        await subject.updateDocuments(library.documents, target: Harness.target, hooks: library.hooks())

        await subject.forgetDocuments([Self.book.id])

        #expect(harness.savedPassages?.files.keys.map { $0 } == [other.id])
    }

    @Test func `clearing removes the passages with the chats' index`() async throws {
        let harness = Harness()
        let subject = MeaningSearchInteractor(provider: harness.provider)
        let library = Library([Self.book])
        await subject.updateDocuments(library.documents, target: Harness.target, hooks: library.hooks())

        try await subject.clear()

        #expect(harness.current.passagesFile == nil)
        #expect(await nearest("Where to travel on holiday?", in: library, with: subject) == nil)
    }

    @Test func `another model reads every file anew, and nothing of the old model's is searched`() async {
        let harness = Harness()
        let subject = MeaningSearchInteractor(provider: harness.provider)
        let library = Library([Self.book])
        await subject.updateDocuments(library.documents, target: Harness.target, hooks: library.hooks())
        let other = MeaningSearchInteractor.Target(baseURL: Harness.target.baseURL, model: "another-embedder")

        let found = await subject.nearestPassages(to: "holiday travel", in: library.documents, target: other, allowance: Self.allowance) { library.texts[$0] }
        #expect(found == nil)
        await subject.updateDocuments(library.documents, target: other, hooks: library.hooks())

        #expect(harness.askedTexts.count >= 120)
        #expect(harness.savedPassages?.model == "another-embedder")
    }

    // MARK: Finding

    @Test func `the passages nearest in meaning are found, nearest first, each knowing its file and place`() async throws {
        let harness = Harness()
        let subject = MeaningSearchInteractor(provider: harness.provider)
        let library = Library([Self.book])
        await subject.updateDocuments(library.documents, target: Harness.target, hooks: library.hooks())

        let found = try #require(await nearest("Where to travel on holiday?", in: library, with: subject))

        #expect(found.map(\.ordinal) == [8])
        #expect(found.first?.documentID == Self.book.id)
        #expect(found.first?.name == "book.txt")
        #expect(found.first?.page == nil)
        #expect(found.first?.text.contains("A summer holiday to travel on.") == true)
        // The question is sent as it was asked, and nothing else is.
        #expect(harness.askedTexts.last == "Where to travel on holiday?")
    }

    @Test func `no file is given more than half the allowance while another has passages, and the allowance is kept to`() async throws {
        let harness = Harness()
        let subject = MeaningSearchInteractor(provider: harness.provider)
        let first = Harness.file("first.txt", passages: (1...45).map { "Holiday \($0)." })
        let second = Harness.file("second.txt", passages: (1...45).map { "Travel \($0)." })
        let library = Library([first, second])
        await subject.updateDocuments(library.documents, target: Harness.target, hooks: library.hooks())

        let found = try #require(await nearest("holiday", in: library, with: subject))

        let lengths = Dictionary(grouping: found, by: \.documentID).mapValues { $0.reduce(0) { $0 + $1.text.count } }
        #expect(lengths.count == 2)
        #expect(lengths.values.allSatisfy { $0 <= Self.allowance / 2 })
        #expect(lengths.values.reduce(0, +) <= Self.allowance)
        #expect(lengths.values.reduce(0, +) > Self.allowance - 2 * PassageFinder().passageLength)
    }

    @Test func `while a file is not wholly read nothing is found, so that the words are searched instead`() async {
        let harness = Harness()
        let subject = MeaningSearchInteractor(provider: harness.provider)
        let library = Library([Self.book])

        #expect(await nearest("Where to travel on holiday?", in: library, with: subject) == nil)
        #expect(harness.askedTexts.isEmpty)
    }

    @Test func `a server that is off when the question is asked finds nothing`() async {
        let harness = Harness()
        let subject = MeaningSearchInteractor(provider: harness.provider)
        let library = Library([Self.book])
        await subject.updateDocuments(library.documents, target: Harness.target, hooks: library.hooks())
        harness.state.withLock { $0.isOff = true }

        #expect(await nearest("Where to travel on holiday?", in: library, with: subject) == nil)
    }

    @Test func `a server too slow with the question finds nothing`() async {
        let harness = Harness()
        let reader = MeaningSearchInteractor(provider: harness.provider)
        let library = Library([Self.book])
        await reader.updateDocuments(library.documents, target: Harness.target, hooks: library.hooks())
        let slow = MeaningSearchDataProvider(
            embed: { _, _, _ in
                try await Task.sleep(for: .seconds(600))
                return [[1, 0, 0]]
            },
            loadPassages: { harness.current.passagesFile }
        )
        let subject = MeaningSearchInteractor(provider: slow, queryTimeout: .milliseconds(20))

        #expect(await nearest("Where to travel on holiday?", in: library, with: subject) == nil)
    }

    @Test func `a question nothing in the files is near finds nothing`() async {
        let harness = Harness()
        let subject = MeaningSearchInteractor(provider: harness.provider)
        let library = Library([Harness.file("log.txt", passages: (1...60).map { "Filler \($0)." })])
        await subject.updateDocuments(library.documents, target: Harness.target, hooks: library.hooks())

        #expect(await nearest("Where to travel on holiday?", in: library, with: subject) == nil)
    }
}
