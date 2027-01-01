import Foundation
@testable import HearthDomain
import Testing

/// What breaks a reading of the chats off, and what it leaves behind: another model chosen while it runs, a chat
/// made private, a server that refuses one chat, a wait in the middle of a chat, and a file of the first version.
struct MeaningSearchReadingTests {
    private typealias Harness = MeaningHarness

    private static let trip = Harness.chat("Trip", ["Where should we travel in summer?", "Somewhere with a beach and good food."])
    private static let money = Harness.chat("Money", ["When is the tax invoice due?"])
    private static let other = MeaningSearchInteractor.Target(baseURL: Harness.target.baseURL, model: "another-embedder")

    @Test func `vectors a reading brings after another model was chosen are not kept, and the new model reads those chats itself`() async {
        let harness = Harness()
        let subject = MeaningSearchInteractor(provider: harness.provider)
        let chats = [Self.trip, Self.money]
        harness.state.withLock { $0.heldModel = Harness.target.model }

        let reading = Task { await subject.update(with: chats, target: Harness.target) }
        await harness.gate.arrival()
        // A search with the new model begins its index while the old model's answer is still on its way.
        #expect(await subject.related(to: "holiday ideas", in: chats, projectID: nil, excluding: [], target: Self.other).isEmpty)
        await harness.gate.open()

        #expect(await reading.value == .stopped)
        #expect(await subject.update(with: chats, target: Self.other) == .finished)
        #expect(harness.current.models.filter { $0 == Self.other.model }.count == 2)
        #expect(zip(harness.current.models, harness.current.asked).filter { $0.0 == Self.other.model }.flatMap(\.1).count == 3)
        #expect(harness.savedIndex?.model == Self.other.model)
        #expect(harness.savedIndex?.messageCount == 3)
    }

    @Test func `a chat made private while the chats are read is never sent and never kept`() async {
        let harness = Harness()
        let subject = MeaningSearchInteractor(provider: harness.provider)
        let hidden = Box<Set<Conversation.ID>>([])
        harness.state.withLock { $0.heldModel = Harness.target.model }

        let reading = Task {
            await subject.update(with: [Self.trip, Self.money], target: Harness.target, isWanted: { !hidden.value.contains($0) })
        }
        await harness.gate.arrival()
        // Whichever chat was not the first to be sent is made private before its turn comes.
        let isMoneyFirst = harness.askedTexts.first == Self.money.messages[0].text
        let late = isMoneyFirst ? Self.trip : Self.money
        hidden.update { $0.insert(late.id) }
        await harness.gate.open()

        #expect(await reading.value == .finished)
        #expect(harness.current.asked.count == 1)
        #expect(!harness.askedTexts.contains(late.messages[0].text))
        #expect(harness.savedIndex?.chats.count == 1)
        #expect(harness.savedIndex?.chats[late.id] == nil)
    }

    @Test func `a chat the server refuses does not hold up the chats after it, and is not asked about again until it changes`() async {
        let harness = Harness()
        let subject = MeaningSearchInteractor(provider: harness.provider)
        let newer = Self.money.updating(updatedAt: Harness.moment + 5)
        harness.state.withLock { $0.refusedText = newer.messages[0].text }

        // The refused chat is the most lately active, and so the first to be read.
        #expect(await subject.update(with: [newer, Self.trip], target: Harness.target) == .finished)
        #expect(harness.current.asked.count == 2)
        #expect(harness.savedIndex?.chats[Self.trip.id]?.messageIDs.count == 2)
        #expect(harness.savedIndex?.chats[newer.id] == nil)

        await subject.update(with: [newer, Self.trip], target: Harness.target)
        #expect(harness.current.asked.count == 2)

        harness.state.withLock { $0.refusedText = nil }
        await subject.update(with: [newer.modified(at: Harness.moment + 9), Self.trip], target: Harness.target)
        #expect(harness.current.asked.count == 3)
        #expect(harness.savedIndex?.messageCount == 3)
    }

    @Test func `a server that refuses chat after chat is not asked about every one`() async {
        let harness = Harness()
        let subject = MeaningSearchInteractor(provider: harness.provider)
        let words = "The same words in every chat."
        let chats = (1...5).map { Harness.chat("Chat \($0)", [words]) }
        harness.state.withLock { $0.refusedText = words }

        #expect(await subject.update(with: chats, target: Harness.target) == .stopped)

        #expect(harness.current.asked.count == MeaningSearchInteractor.failureLimit)
    }

    @Test func `a wait in the middle of a chat keeps the vectors made so far, and only the rest is asked for afterwards`() async {
        let harness = Harness()
        let subject = MeaningSearchInteractor(provider: harness.provider)
        let long = Harness.chat("Long", (1...40).map { "Message number \($0) of the chat." })
        let askCount = Box(0)

        // Asked before the chat and before its second request, when it says to wait.
        let end = await subject.update(with: [long], target: Harness.target, isPaused: {
            askCount.update { $0 += 1 }
            return askCount.value > 1
        })
        #expect(end == .paused)
        #expect(harness.current.asked.map(\.count) == [16])
        #expect(harness.savedIndex?.chats[long.id]?.messageIDs.count == 16)

        #expect(await subject.update(with: [long], target: Harness.target) == .finished)
        #expect(harness.current.asked.map(\.count) == [16, 16, 8])
        #expect(Set(harness.askedTexts).count == 40)
        #expect(harness.savedIndex?.chats[long.id]?.modifiedAt == long.modifiedAt)
    }

    @Test func `a model that wants telling what a text is for is told, for the messages and for what is searched for`() async {
        let harness = Harness()
        let subject = MeaningSearchInteractor(provider: harness.provider)
        let target = MeaningSearchInteractor.Target(baseURL: Harness.target.baseURL, model: "nomic-embed-text:latest")

        await subject.update(with: [Self.money], target: target)
        _ = await subject.related(to: "holiday ideas", in: [Self.money], projectID: nil, excluding: [], target: target)

        #expect(harness.askedTexts == ["search_document: When is the tax invoice due?", "search_query: holiday ideas"])
    }

    @Test(arguments: [
        ("nomic-embed-text", "search_query: ", "search_document: "),
        ("Nomic-Embed-Text-v2-moe:latest", "search_query: ", "search_document: "),
        ("mxbai-embed-large:335m", "Represent this sentence for searching relevant passages: ", ""),
        ("made-up-embedder", "", ""),
        ("library/nomic-embed-text", "", "")
    ])
    func `only the models known to want one are given a prefix, by how their names begin`(name: String, query: String, document: String) {
        #expect(EmbeddingModelRule.prefixes(for: name) == EmbeddingModelRule.TaskPrefixes(query: query, document: document))
    }

    @Test(arguments: ["HMI1", "HMI2"])
    func `a file of an earlier version, made without prefixes or not saying its server, is read as no index and everything is read again`(
        mark: String
    ) async {
        let harness = Harness()
        await MeaningSearchInteractor(provider: harness.provider).update(with: [Self.trip, Self.money], target: Harness.target)
        let file = harness.current.file ?? Data()
        #expect(file.prefix(4) == Data("HMI3".utf8))
        harness.state.withLock { $0.file = Data(mark.utf8) + file.dropFirst(4) }
        #expect(harness.savedIndex == nil)

        await MeaningSearchInteractor(provider: harness.provider).update(with: [Self.trip, Self.money], target: Harness.target)

        #expect(harness.askedTexts.count == 6)
        #expect(harness.savedIndex?.messageCount == 3)
    }

    @Test func `a server too slow with what was typed is not waited for`() async {
        let harness = Harness()
        await MeaningSearchInteractor(provider: harness.provider).update(with: [Self.trip], target: Harness.target)
        let slow = MeaningSearchDataProvider(
            embed: { _, _, _ in
                try await Task.sleep(for: .seconds(600))
                return [[1, 0, 0]]
            },
            load: { harness.current.file }
        )
        let subject = MeaningSearchInteractor(provider: slow, queryTimeout: .milliseconds(20))

        #expect(await subject.related(to: "holiday ideas", in: [Self.trip], projectID: nil, excluding: [], target: Harness.target).isEmpty)
    }
}
