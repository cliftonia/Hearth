import Foundation
@testable import HearthDomain
import Testing

/// Reading the chats into the index of meanings and searching it, with a made-up server that needs no network.
struct MeaningSearchInteractorTests {
    private typealias Harness = MeaningHarness

    private static let trip = Harness.chat("Trip", ["Where should we travel in summer?", "Somewhere with a beach and good food."])
    private static let money = Harness.chat("Money", ["When is the tax invoice due?"])
    private static let mixed = Harness.chat("Notes", ["A holiday on a small budget."])

    private func related(
        _ query: String,
        with subject: MeaningSearchInteractor,
        in chats: [Conversation],
        projectID: Project.ID? = nil,
        excluding excluded: Set<Conversation.ID> = []
    ) async -> [ChatSearchResult] {
        await subject.related(to: query, in: chats, projectID: projectID, excluding: excluded, target: Harness.target)
    }

    @Test func `only new and changed chats are sent to the server, a changed chat only for its new words, and a deleted chat is let go of`() async {
        let harness = Harness()
        let subject = MeaningSearchInteractor(provider: harness.provider)

        #expect(await subject.update(with: [Self.trip, Self.money], target: Harness.target) == .finished)
        #expect(harness.askedTexts.count == 3)
        #expect(await subject.update(with: [Self.trip, Self.money], target: Harness.target) == .finished)
        #expect(harness.askedTexts.count == 3)

        let added = Message(role: .user, text: "And what about the holiday budget?")
        let changed = Self.trip.updating(messages: Self.trip.messages + [added]).modified(at: Harness.moment + 1)
        await subject.update(with: [changed, Self.money], target: Harness.target)
        #expect(harness.askedTexts.dropFirst(3) == ["And what about the holiday budget?"])
        #expect(harness.savedIndex?.chats[changed.id]?.messageIDs == changed.messages.map(\.id))

        await subject.update(with: [changed], target: Harness.target)
        #expect(harness.askedTexts.count == 4)
        #expect(harness.savedIndex?.chats.keys.map { $0 } == [changed.id])
    }

    @Test func `progress is told as the chats are read, and ends with every message read`() async {
        let harness = Harness()
        let subject = MeaningSearchInteractor(provider: harness.provider)
        let told = Box<[MeaningIndexProgress]>([])

        let chats = [Self.trip, Self.money, Harness.chat("Short", ["Thanks!"])]
        await subject.update(with: chats, target: Harness.target, onProgress: { progress in told.update { $0.append(progress) } })

        #expect(told.value.first == MeaningIndexProgress(read: 0, total: 3))
        #expect(told.value.last == MeaningIndexProgress(read: 3, total: 3))
    }

    @Test func `a private chat is never sent to the server, and one made private is let go of`() async {
        let harness = Harness()
        let subject = MeaningSearchInteractor(provider: harness.provider)
        let secret = Harness.chat("Surprise", ["A summer holiday for her birthday."], isPrivate: true)

        await subject.update(with: [secret, Self.money], target: Harness.target)
        #expect(harness.askedTexts == ["When is the tax invoice due?"])
        #expect(await related("holiday ideas", with: subject, in: [secret, Self.money]).isEmpty)

        let hidden = Self.money.updating(isPrivate: true).modified(at: Harness.moment + 1)
        await subject.update(with: [secret, hidden], target: Harness.target)
        // Only the one message, and the words searched for, were ever sent.
        #expect(harness.askedTexts == ["When is the tax invoice due?", "holiday ideas"])
        #expect(harness.savedIndex?.chats.isEmpty == true)
    }

    @Test func `messages are sent a few at a time`() async {
        let harness = Harness()
        let subject = MeaningSearchInteractor(provider: harness.provider)
        let long = Harness.chat("Long", (1...40).map { "Message number \($0) of the chat." })

        await subject.update(with: [long], target: Harness.target)

        #expect(harness.current.asked.map(\.count) == [16, 16, 8])
    }

    @Test func `the index is read from its file by the next launch, and nothing is sent again`() async {
        let harness = Harness()
        await MeaningSearchInteractor(provider: harness.provider).update(with: [Self.trip, Self.money], target: Harness.target)

        let subject = MeaningSearchInteractor(provider: harness.provider)
        #expect(await subject.update(with: [Self.trip, Self.money], target: Harness.target) == .finished)

        #expect(harness.askedTexts.count == 3)
        #expect(await related("holiday ideas", with: subject, in: [Self.trip, Self.money]).map(\.conversationID) == [Self.trip.id])
    }

    @Test func `another model, or vectors of another length, throw the index away and everything is read again`() async {
        let harness = Harness()
        let subject = MeaningSearchInteractor(provider: harness.provider)
        await subject.update(with: [Self.trip, Self.money], target: Harness.target)

        let other = MeaningSearchInteractor.Target(baseURL: Harness.target.baseURL, model: "another-embedder")
        await subject.update(with: [Self.trip, Self.money], target: other)
        #expect(harness.askedTexts.count == 6)
        #expect(harness.savedIndex?.model == "another-embedder")

        harness.state.withLock { $0.length = 5 }
        let added = Message(role: .assistant, text: "At the end of the month.")
        let changed = Self.money.updating(messages: Self.money.messages + [added]).modified(at: Harness.moment + 1)
        #expect(await subject.update(with: [Self.trip, changed], target: other) == .finished)
        // The new message's vector showed the new length; then all four messages were read again.
        #expect(harness.askedTexts.count == 6 + 1 + 4)
        #expect(harness.savedIndex?.dimension == 5)
        #expect(harness.savedIndex?.messageCount == 4)
    }

    @Test func `the chats nearest in meaning are found nearest first, once each, by the message that is nearest`() async throws {
        let harness = Harness()
        let subject = MeaningSearchInteractor(provider: harness.provider)
        let chats = [Self.money, Self.mixed, Self.trip]
        await subject.update(with: chats, target: Harness.target)

        let found = await related("holiday ideas", with: subject, in: chats)

        // The chat about tax is nothing like it, and is left out by the floor.
        #expect(found.map(\.conversationID) == [Self.trip.id, Self.mixed.id])
        let match = try #require(found.first?.match)
        #expect(match.messageID == Self.trip.messages[0].id)
        #expect(match.role == .user)
        #expect(match.snippet.text == "Where should we travel in summer?")
        #expect(match.snippet.emphasis.isEmpty)
        #expect(harness.current.asked.last == ["holiday ideas"])
    }

    @Test func `chats the words already found are left out, and only a project's chats are found while it is looked at`() async {
        let harness = Harness()
        let subject = MeaningSearchInteractor(provider: harness.provider)
        let project = Project.ID(UUID())
        let filed = Harness.chat("Filed", ["Travel plans for the summer."], projectID: project)
        let chats = [Self.trip, Self.mixed, filed]
        await subject.update(with: chats, target: Harness.target)

        #expect(await related("holiday", with: subject, in: chats, excluding: [Self.trip.id, filed.id]).map(\.conversationID) == [Self.mixed.id])
        #expect(await related("holiday", with: subject, in: chats, projectID: project).map(\.conversationID) == [filed.id])
    }

    @Test func `a server that is off ends the reading quietly and finds nothing, and the reading goes on when it is back`() async {
        let harness = Harness()
        let subject = MeaningSearchInteractor(provider: harness.provider)
        await subject.update(with: [Self.trip], target: Harness.target)
        harness.state.withLock { $0.isOff = true }

        #expect(await subject.update(with: [Self.trip, Self.money], target: Harness.target) == .stopped)
        #expect(await related("holiday ideas", with: subject, in: [Self.trip, Self.money]).isEmpty)

        harness.state.withLock { $0.isOff = false }
        #expect(await subject.update(with: [Self.trip, Self.money], target: Harness.target) == .finished)
        #expect(harness.askedTexts == Self.trip.messages.map(\.text) + ["When is the tax invoice due?"])
    }

    @Test(arguments: ["made-up-embedder:cloud", "embedder:335m-cloud", "openai::text-embedder"])
    func `nothing is ever sent to a model the server passes on, or to a cloud provider's`(model: String) async {
        let harness = Harness()
        let subject = MeaningSearchInteractor(provider: harness.provider)
        await subject.update(with: [Self.trip], target: Harness.target)
        let cloud = MeaningSearchInteractor.Target(baseURL: Harness.target.baseURL, model: model)

        #expect(await subject.update(with: [Self.trip, Self.money], target: cloud) == .stopped)
        #expect(await subject.related(to: "holiday ideas", in: [Self.trip], projectID: nil, excluding: [], target: cloud).isEmpty)

        #expect(Set(harness.current.models) == ["made-up-embedder"])
        #expect(harness.askedTexts.count == 2)
    }

    @Test func `nothing is sent while the reading is asked to wait`() async {
        let harness = Harness()
        let subject = MeaningSearchInteractor(provider: harness.provider)

        #expect(await subject.update(with: [Self.trip], target: Harness.target, isPaused: { true }) == .paused)

        #expect(harness.askedTexts.isEmpty)
    }

    @Test func `clearing removes the file and what was read, and a search of one letter asks nothing`() async throws {
        let harness = Harness()
        let subject = MeaningSearchInteractor(provider: harness.provider)
        await subject.update(with: [Self.trip], target: Harness.target)
        #expect(await related("h", with: subject, in: [Self.trip]).isEmpty)
        #expect(harness.askedTexts.count == 2)

        try await subject.clear()

        #expect(harness.current.file == nil)
        #expect(await related("holiday ideas", with: subject, in: [Self.trip]).isEmpty)
        #expect(harness.askedTexts.count == 2)
    }
}
