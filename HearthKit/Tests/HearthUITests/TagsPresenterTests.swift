import Foundation
import HearthDomain
@testable import HearthUI
import Testing

/// The sheet that tags a chat: what it lists, and how typing and tapping change the chat's tags.
@MainActor
struct TagsPresenterTests {
    /// Notes that the sheet asked to be closed.
    @MainActor
    final class Closer: TagsPresenterDelegate {
        private(set) var isClosed = false
        private(set) var isAskedBack = false

        func tagsPresenterDidFinish(_ presenter: TagsPresenter) {
            isClosed = true
        }

        func tagsPresenterDidFailAfterDismissal(_ presenter: TagsPresenter) {
            isAskedBack = true
        }
    }

    private static let garden = Conversation(title: "Garden", tags: ["to do", "Plants"])
    private static let herbs = Conversation(title: "Herbs", tags: ["plants", "kitchen", "Archive"])
    private static let boat = Conversation(title: "Boat")

    /// What a disk that cannot be written to throws.
    private struct DiskFull: Error {}

    /// The sheet opened for the garden chat, over the three saved chats.
    ///
    /// - Parameter failsWrites: Whether every save fails, as on a full disk.
    private func makeTestSubject(failsWrites: Bool = false) async throws -> (subject: TagsPresenter, store: ConversationStore) {
        let stored = [Self.garden, Self.herbs, Self.boat]
        let provider = ConversationDataProvider(
            loadAll: { stored },
            save: { _ in
                if failsWrites { throw DiskFull() }
            },
            delete: { _ in },
            deleteAll: {}
        )
        let store = ConversationStore(provider: provider)
        try await store.load()
        let subject = TagsPresenter(conversationStore: store)
        subject.begin(for: Self.garden.id)
        return (subject, store)
    }

    @Test func `every tag in use is listed with its chats counted, the chat's own first, each in the order of the tags in use`() async throws {
        let (subject, _) = try await makeTestSubject()

        #expect(subject.rows == [
            TagRowViewConfiguration(name: "Plants", count: 2, isOn: true),
            TagRowViewConfiguration(name: "to do", count: 1, isOn: true),
            TagRowViewConfiguration(name: "Archive", count: 1, isOn: false),
            TagRowViewConfiguration(name: "kitchen", count: 1, isOn: false)
        ])
    }

    @Test func `a comma cuts the field at once, before anything is saved, so what is typed meanwhile is kept`() async throws {
        let (subject, store) = try await makeTestSubject()

        subject.viewModel.draft = "#Seeds"
        #expect(subject.draftChangedAction() == nil)
        #expect(subject.viewModel.draft == "#Seeds")

        subject.viewModel.draft = "#Seeds,"
        let finished = try #require(subject.draftChangedAction())
        // The field is already cut and nothing has been waited for: the letters typed next land in it and stay.
        #expect(finished == "#Seeds" && subject.viewModel.draft.isEmpty)
        subject.viewModel.draft += " dri"
        await subject.addAction(finished)
        subject.viewModel.draft += "nks"

        #expect(subject.viewModel.draft == " drinks")
        #expect(store.conversation(for: Self.garden.id)?.tags == ["to do", "Plants", "Seeds"])
    }

    @Test func `Return empties the field at once and adds what was typed, and a pasted list adds all but what follows its last comma`() async throws {
        let (subject, store) = try await makeTestSubject()

        subject.viewModel.draft = "#Seeds"
        let typed = try #require(subject.submitAction())
        #expect(subject.viewModel.draft.isEmpty)
        await subject.addAction(typed)
        #expect(store.conversation(for: Self.garden.id)?.tags == ["to do", "Plants", "Seeds"])
        #expect(subject.submitAction() == nil)

        subject.viewModel.draft = "KITCHEN, soil,spa"
        await subject.addAction(try #require(subject.draftChangedAction()))

        #expect(subject.viewModel.draft == "spa")
        #expect(store.conversation(for: Self.garden.id)?.tags == ["to do", "Plants", "Seeds", "kitchen", "soil"])
    }

    @Test func `a tap gives the chat a tag or takes it away at once, and no row moves or goes while the sheet is open`() async throws {
        let (subject, store) = try await makeTestSubject()

        await subject.toggleAction(subject.rows[2])
        await subject.toggleAction(subject.rows[0])
        await subject.toggleAction(subject.rows[1])

        #expect(store.conversation(for: Self.garden.id)?.tags == ["Archive"])
        // The rows stand where they stood: "to do", which no chat carries now, stays, unticked, with no chats.
        #expect(subject.rows == [
            TagRowViewConfiguration(name: "plants", count: 1, isOn: false),
            TagRowViewConfiguration(name: "to do", count: 0, isOn: false),
            TagRowViewConfiguration(name: "Archive", count: 2, isOn: true),
            TagRowViewConfiguration(name: "kitchen", count: 1, isOn: false)
        ])

        // A row with no chats gives the tag back, and the sheet opened again lists what is then in use.
        await subject.toggleAction(subject.rows[1])
        #expect(subject.rows[1] == TagRowViewConfiguration(name: "to do", count: 1, isOn: true))
        await subject.toggleAction(subject.rows[1])
        subject.begin(for: Self.garden.id)
        #expect(subject.rows.map(\.name) == ["Archive", "kitchen", "plants"])
    }

    @Test func `a tag typed that was not listed is listed first, and one that was is ticked where it stands`() async throws {
        let (subject, _) = try await makeTestSubject()

        await subject.addAction("seeds, KITCHEN")
        await subject.addAction("soil")

        #expect(subject.rows.map(\.name) == ["soil", "seeds", "Plants", "to do", "Archive", "kitchen"])
        #expect(subject.rows.map(\.isOn) == [true, true, true, true, false, true])
    }

    @Test func `at eight tags the sheet says the chat is full, and Done closes it`() async throws {
        let (subject, store) = try await makeTestSubject()
        let closer = Closer()
        subject.delegate = closer
        #expect(!subject.isFull)

        await subject.addAction("a,b,c,d,e,f,g")

        #expect(subject.isFull)
        #expect(store.conversation(for: Self.garden.id)?.tags.count == TagRule.maximumCount)

        await subject.closeAction()
        #expect(closer.isClosed)
    }

    @Test func `Done, Escape and a swipe add a tag that was typed and not entered`() async throws {
        let (subject, store) = try await makeTestSubject()
        let closer = Closer()
        subject.delegate = closer

        subject.viewModel.draft = "seeds"
        await subject.closeAction()

        #expect(closer.isClosed && subject.viewModel.draft.isEmpty)
        #expect(store.conversation(for: Self.garden.id)?.tags == ["to do", "Plants", "seeds"])

        // Put away by a swipe, the sheet is only told afterwards.
        subject.begin(for: Self.garden.id)
        subject.viewModel.draft = "soil"
        await subject.dismissedAction()
        await subject.dismissedAction()

        #expect(store.conversation(for: Self.garden.id)?.tags == ["to do", "Plants", "seeds", "soil"])
    }

    @Test func `Done leaves the sheet open, with what was typed, when the tag cannot be saved`() async throws {
        let (subject, store) = try await makeTestSubject(failsWrites: true)
        let closer = Closer()
        subject.delegate = closer

        subject.viewModel.draft = "seeds"
        await subject.closeAction()

        #expect(!closer.isClosed && subject.viewModel.isShowingSaveFailure)
        #expect(subject.viewModel.draft == "seeds")
        #expect(store.conversation(for: Self.garden.id)?.tags == ["to do", "Plants"])
    }

    @Test(arguments: [true, false])
    func `a sheet swiped away comes back only when the tag typed could not be saved`(failsWrites: Bool) async throws {
        let (subject, _) = try await makeTestSubject(failsWrites: failsWrites)
        let closer = Closer()
        subject.delegate = closer

        subject.viewModel.draft = "seeds"
        await subject.dismissedAction()

        #expect(closer.isAskedBack == failsWrites)
        #expect(subject.viewModel.isShowingSaveFailure == failsWrites)
        #expect(subject.viewModel.draft.isEmpty != failsWrites)
    }

    @Test func `a sheet swiped away while a tick is being saved comes back if it could not be`() async throws {
        let (subject, _) = try await makeTestSubject(failsWrites: true)
        let closer = Closer()
        subject.delegate = closer

        let row = try #require(subject.rows.first)
        async let toggled: Void = subject.toggleAction(row)
        await Task.yield()
        await subject.dismissedAction()
        await toggled

        #expect(closer.isAskedBack)
    }

    @Test func `the sheet closes once its chat has gone, and changes nothing`() async throws {
        let (subject, store) = try await makeTestSubject()
        let closer = Closer()
        subject.delegate = closer
        subject.chatChangedAction()
        #expect(!subject.isChatGone && !closer.isClosed)

        try await store.deleteRemote(Self.garden.id)
        #expect(subject.isChatGone)
        subject.viewModel.draft = "seeds"
        subject.chatChangedAction()

        #expect(closer.isClosed && subject.viewModel.draft.isEmpty)
        #expect(subject.rows.allSatisfy { !$0.isOn })
    }

    @Test func `a tap or a tag typed after the chat has gone closes the sheet`() async throws {
        let (subject, store) = try await makeTestSubject()
        let closer = Closer()
        subject.delegate = closer
        let row = subject.rows[2]
        try await store.deleteRemote(Self.garden.id)

        await subject.toggleAction(row)

        #expect(closer.isClosed)
        #expect(store.tags.map(\.name) == ["Archive", "kitchen", "plants"])
    }

    /// A save that waits until it is let go, and then fails or not.
    @MainActor
    private final class Gate {
        private(set) var isWaiting = false
        private var resume: CheckedContinuation<Void, Never>?
        var fails = false

        func pass() async throws {
            isWaiting = true
            await withCheckedContinuation { resume = $0 }
            isWaiting = false
            if fails { throw DiskFull() }
        }

        func open() {
            resume?.resume()
            resume = nil
        }

        func waitUntilReached() async {
            while !isWaiting { await Task.yield() }
        }
    }

    private func makeGatedSubject(_ gate: Gate) async throws -> (subject: TagsPresenter, closer: Closer) {
        let stored = [Self.garden, Self.herbs, Self.boat]
        let store = ConversationStore(
            provider: ConversationDataProvider(loadAll: { stored }, save: { _ in try await gate.pass() }, delete: { _ in }, deleteAll: {})
        )
        try await store.load()
        let subject = TagsPresenter(conversationStore: store)
        let closer = Closer()
        subject.delegate = closer
        subject.begin(for: Self.garden.id)
        return (subject, closer)
    }

    @Test(.timeLimit(.minutes(5)), arguments: [false, true])
    func `Done waits for a tag entered just before, and stays open with it if it cannot be saved`(fails: Bool) async throws {
        let gate = Gate()
        gate.fails = fails
        let (subject, closer) = try await makeGatedSubject(gate)

        let adding = Task { await subject.addAction("seeds") }
        await gate.waitUntilReached()
        let closing = Task { await subject.closeAction() }
        for _ in 0 ..< 50 { await Task.yield() }
        #expect(!closer.isClosed)

        gate.open()
        _ = await adding.value
        await closing.value
        #expect(closer.isClosed == !fails)
        #expect(subject.viewModel.draft.isEmpty == !fails)
        #expect(subject.viewModel.isShowingSaveFailure == fails)
    }

    @Test(.timeLimit(.minutes(5)))
    func `a sheet opened for another chat is not closed by the one before it, nor given its text`() async throws {
        let gate = Gate()
        gate.fails = true
        let (subject, closer) = try await makeGatedSubject(gate)

        subject.viewModel.draft = "seeds"
        let closing = Task { await subject.closeAction() }
        await gate.waitUntilReached()
        // A second Done while the first still waits does nothing.
        await subject.closeAction()
        #expect(!closer.isClosed)
        subject.begin(for: Self.boat.id)
        gate.open()
        await closing.value

        #expect(!closer.isClosed && subject.viewModel.draft.isEmpty)
        #expect(subject.rows.allSatisfy { !$0.isOn })
    }
}
