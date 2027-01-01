import Foundation
@testable import HearthDomain
import Testing

/// When the files of the indexes are written as a reading goes on, which server an index says it was made on, and
/// what is kept of a chat or a file that went while the server was answering.
struct MeaningSearchSavingTests {
    private typealias Harness = MeaningHarness

    private static let trip = Harness.chat("Trip", ["Where should we travel in summer?", "Somewhere with a beach and good food."])
    private static let money = Harness.chat("Money", ["When is the tax invoice due?"])
    private static let elsewhere = MeaningSearchInteractor.Target(baseURL: URL(filePath: "/another-server"), model: Harness.target.model)
    private static let book = Harness.file("book.txt", passages: (1...60).map { "Filler \($0)." })
    private static let documents = [ProjectDocument(describing: book)]

    /// What a reading of the book asks, with the clock put on by the given seconds each time it tells how far it is.
    private static func hooks(clock: Box<Date>, step: TimeInterval) -> MeaningSearchInteractor.DocumentHooks {
        MeaningSearchInteractor.DocumentHooks(
            isPaused: { false },
            text: { _ in book.text },
            onProgress: { _, _ in clock.update { $0 += step } }
        )
    }

    // MARK: Writing as it goes

    @Test(arguments: [(0.0, 1), (61.0, 2)])
    func `the chats' file is written at the end, and before it once a minute has gone by with something read`(step: TimeInterval, saveCount: Int) async {
        let harness = Harness()
        let clock = Box(Harness.moment)
        let subject = MeaningSearchInteractor(provider: harness.provider, now: { clock.value })

        // The clock is put on as the reading begins and after each chat.
        await subject.update(with: [Self.trip, Self.money], target: Harness.target, onProgress: { _ in clock.update { $0 += step } })

        #expect(harness.current.saveCount == saveCount)
        #expect(harness.savedIndex?.messageCount == 3)
    }

    @Test(arguments: [(0.0, 1), (61.0, 3)])
    func `a long file's passages are written as they are read, once a minute has gone by`(step: TimeInterval, saveCount: Int) async {
        let harness = Harness()
        let clock = Box(Harness.moment)
        let subject = MeaningSearchInteractor(provider: harness.provider, now: { clock.value })

        // Four requests: the clock is put on after each, so the second, third and fourth find a minute gone.
        await subject.updateDocuments(Self.documents, target: Harness.target, hooks: Self.hooks(clock: clock, step: step))

        #expect(harness.current.passagesSaveCount == saveCount)
        #expect(harness.savedPassages?.isWhole(Self.book.id, fingerprint: Self.documents[0].fingerprint) == true)
    }

    @Test func `what was read is written when asked, as when the app goes out of sight, and not twice`() async {
        let harness = Harness()
        let subject = MeaningSearchInteractor(provider: harness.provider)
        let written = Box<[Int]>([])

        // Asked as the reading begins, with nothing read, and after each chat, before the reading's own writing.
        await subject.update(with: [Self.trip, Self.money], target: Harness.target, onProgress: { _ in
            await subject.saveUnsaved()
            written.update { $0.append(harness.savedIndex?.messageCount ?? 0) }
        })

        #expect(written.value.sorted() == [0, 1, 3] || written.value.sorted() == [0, 2, 3])
        #expect(harness.current.saveCount == 2)
    }

    @Test func `what was read of a file is written when asked, and clearing leaves nothing to write`() async throws {
        let harness = Harness()
        let subject = MeaningSearchInteractor(provider: harness.provider)
        let written = Box<[Int]>([])
        let hooks = MeaningSearchInteractor.DocumentHooks(isPaused: { false }, text: { _ in Self.book.text }, onProgress: { id, _ in
            await subject.saveUnsaved()
            written.update { $0.append(harness.savedPassages?.files[id]?.vectors.count ?? 0) }
        })

        await subject.updateDocuments(Self.documents, target: Harness.target, hooks: hooks)
        #expect(written.value == [16, 32, 48, 60].map { $0 * 3 })

        try await subject.clear()
        await subject.saveUnsaved()
        #expect(harness.current.passagesFile == nil)
        #expect(harness.current.file == nil)
    }

    // MARK: The server an index was made on

    @Test func `another server under the same model's name throws both indexes away, and no address is written`() async throws {
        let harness = Harness()
        let subject = MeaningSearchInteractor(provider: harness.provider)
        let chats = [Self.trip, Self.money]
        let clock = Box(Harness.moment)
        await subject.update(with: chats, target: Harness.target)
        await subject.updateDocuments(Self.documents, target: Harness.target, hooks: Self.hooks(clock: clock, step: 0))
        #expect(harness.savedIndex?.isMadeBy(model: Harness.target.model, baseURL: Harness.target.baseURL) == true)
        #expect(harness.savedPassages?.isMadeBy(model: Harness.target.model, baseURL: Harness.target.baseURL) == true)

        // A search at the other server finds nothing of the first one's, and sends nothing.
        #expect(await subject.related(to: "holiday ideas", in: chats, projectID: nil, excluding: [], target: Self.elsewhere).isEmpty)
        #expect(harness.askedTexts.count == 3 + 60)

        await subject.update(with: chats, target: Self.elsewhere)
        await subject.updateDocuments(Self.documents, target: Self.elsewhere, hooks: Self.hooks(clock: clock, step: 0))

        #expect(harness.askedTexts.count == 2 * (3 + 60))
        #expect(harness.current.servers.suffix(2 + 4).allSatisfy { $0 == Self.elsewhere.baseURL })
        let file = try #require(harness.current.file)
        let passagesFile = try #require(harness.current.passagesFile)
        #expect(harness.savedIndex?.server == MeaningVector.fingerprint(Self.elsewhere.baseURL.absoluteString))
        #expect(harness.savedPassages?.server == harness.savedIndex?.server)
        #expect(file.range(of: Data("another-server".utf8)) == nil)
        #expect(passagesFile.range(of: Data("another-server".utf8)) == nil)
    }

    @Test func `an index read from its file is kept for its own server and thrown away for another`() async {
        let harness = Harness()
        let chats = [Self.trip, Self.money]
        await MeaningSearchInteractor(provider: harness.provider).update(with: chats, target: Harness.target)

        await MeaningSearchInteractor(provider: harness.provider).update(with: chats, target: Harness.target)
        #expect(harness.askedTexts.count == 3)

        await MeaningSearchInteractor(provider: harness.provider).update(with: chats, target: Self.elsewhere)
        #expect(harness.askedTexts.count == 6)
    }

    // MARK: Gone while the server answered

    @Test func `a chat that went while its only request was with the server keeps nothing`() async {
        let harness = Harness()
        let subject = MeaningSearchInteractor(provider: harness.provider)

        // Wanted until its request has been sent, and not after.
        let end = await subject.update(with: [Self.money], target: Harness.target, isWanted: { _ in harness.askedTexts.isEmpty })

        #expect(end == .finished)
        #expect(harness.askedTexts.count == 1)
        #expect(await subject.index?.chats[Self.money.id] == nil)
        #expect(harness.savedIndex?.messageCount ?? 0 == 0)
    }

    @Test func `a file removed while its passages were with the server keeps nothing, and no more of it is sent`() async {
        let harness = Harness()
        let subject = MeaningSearchInteractor(provider: harness.provider)
        var hooks = Self.hooks(clock: Box(Harness.moment), step: 0)
        hooks.isWanted = { _ in harness.askedTexts.isEmpty }

        #expect(await subject.updateDocuments(Self.documents, target: Harness.target, hooks: hooks) == .finished)

        #expect(harness.askedTexts.count == 16)
        #expect(await subject.passages?.files[Self.book.id] == nil)
        #expect(harness.savedPassages?.files[Self.book.id] == nil)
    }
}
