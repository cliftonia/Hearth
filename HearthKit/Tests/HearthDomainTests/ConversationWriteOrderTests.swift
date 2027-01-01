import Foundation
@testable import HearthDomain
import Testing

/// A disk whose writes finish only when a test lets each go, in whatever order it likes, as writes handed to the
/// file system away from the main actor may.
actor HeldWrites<Value: Sendable> {
    private var held: [(value: Value, finish: CheckedContinuation<Void, Never>)] = []
    /// Those waiting for a number of writes to be held at once.
    private var waiting: [(count: Int, resume: CheckedContinuation<Void, Never>)] = []
    /// What has reached the disk, in the order it did.
    private(set) var written: [Value] = []

    /// How many writes have been begun and not yet let go.
    var heldCount: Int {
        held.count
    }

    /// A write: it waits to be let go, and only then has it reached the disk.
    func write(_ value: Value) async {
        await withCheckedContinuation { finish in
            held.append((value, finish))
            let ready = waiting.filter { $0.count <= held.count }
            waiting.removeAll { $0.count <= held.count }
            ready.forEach { $0.resume.resume() }
        }
        written.append(value)
    }

    /// Lets go the write begun last of those held, so that a later write overtakes an earlier one where it can.
    func finishNewest() {
        held.popLast()?.finish.resume()
    }

    /// Waits until `count` writes are held at once, however long the machine takes to get there: it is told, and
    /// does not look at a clock. For what a test expects to happen.
    func waitUntilHeld(_ count: Int) async {
        guard held.count < count else {
            return
        }
        await withCheckedContinuation { waiting.append((count, $0)) }
    }
}

/// Gives the other work a test began its turns on the main actor, ending early once `count` writes are held. For
/// what a test expects not to happen: it counts turns, not time, and a test that passes does so however long each
/// turn took.
@MainActor
func settle<Value: Sendable>(_ disk: HeldWrites<Value>, short count: Int, turns: Int = 300) async {
    var left = turns
    while left > 0, await disk.heldCount < count {
        left -= 1
        await Task.yield()
    }
}

/// Two writes of one chat reach the disk in the order they were asked for, whatever order the disk finishes in.
@MainActor
struct ConversationWriteOrderTests {
    private let garden = Conversation(title: "Garden", updatedAt: Date(timeIntervalSince1970: 100))
    private let boat = Conversation(title: "Boat", updatedAt: Date(timeIntervalSince1970: 200))

    /// A store over the two chats whose disk is the given one.
    private func makeTestSubject(disk: HeldWrites<Conversation>) async throws -> ConversationStore {
        let stored = [garden, boat]
        let provider = ConversationDataProvider(loadAll: { stored }, save: { await disk.write($0) }, delete: { _ in }, deleteAll: {})
        let subject = ConversationStore(provider: provider)
        try await subject.load()
        return subject
    }

    /// Lets every write go, the newest held first, until the given number have reached the disk.
    private func finish(_ count: Int, on disk: HeldWrites<Conversation>) async {
        while await disk.written.count < count {
            await disk.finishNewest()
            await Task.yield()
        }
    }

    @Test(.timeLimit(.minutes(5)))
    func `a rename, a tag and a pin of one chat reach the disk in order, though the disk would finish the last first`() async throws {
        let disk = HeldWrites<Conversation>()
        let subject = try await makeTestSubject(disk: disk)
        let id = garden.id

        let changes = [
            Task { try await subject.rename(id, to: "Kitchen garden") },
            Task { try await subject.addTags("plants", to: id) },
            Task { try await subject.setPinned(true, for: id) }
        ]
        // Were the writes not kept in order, all three would come to be held at once and finish last first.
        await disk.waitUntilHeld(1)
        await settle(disk, short: 3)
        await finish(3, on: disk)
        for change in changes {
            try await change.value
        }

        let kept = try #require(subject.conversation(for: id))
        #expect(kept.title == "Kitchen garden" && kept.tags == ["plants"] && kept.isPinned)
        // What the disk was left with is the chat as the store holds it, and each write was later than the one before.
        #expect(await disk.written.last == kept)
        #expect(await disk.written.map(\.modifiedAt) == disk.written.map(\.modifiedAt).sorted())
        #expect(subject.writeOrder.pendingCount == 0)
    }

    @Test(.timeLimit(.minutes(5)))
    func `writes of different chats do not wait for each other`() async throws {
        let disk = HeldWrites<Conversation>()
        let subject = try await makeTestSubject(disk: disk)

        let first = Task { try await subject.rename(garden.id, to: "Beds") }
        let second = Task { try await subject.rename(boat.id, to: "Dinghy") }
        await disk.waitUntilHeld(2)

        // Both are under way at once, neither having finished.
        #expect(await disk.heldCount == 2)
        #expect(subject.writeOrder.pendingCount == 2)
        await finish(2, on: disk)
        try await first.value
        try await second.value
        #expect(subject.writeOrder.pendingCount == 0)
    }

    @Test(.timeLimit(.minutes(5)))
    func `a change from another device waits behind a save of the same chat that is under way`() async throws {
        let disk = HeldWrites<Conversation>()
        let subject = try await makeTestSubject(disk: disk)
        let remote = garden.updating(title: "From the other device").modified(at: Date(timeIntervalSince1970: 5_000))

        let local = Task { try await subject.rename(garden.id, to: "Typed here") }
        let received = Task { try await subject.applyRemote(remote) }
        await disk.waitUntilHeld(1)
        await settle(disk, short: 2)
        await finish(2, on: disk)
        try await local.value
        try await received.value

        #expect(await disk.written.map(\.title) == ["Typed here", "From the other device"])
        #expect(subject.conversation(for: garden.id)?.title == "From the other device")
    }

    @Test(.timeLimit(.minutes(5)))
    func `a tag given while a copy from another device is being written is given to that copy, in the list and on disk`() async throws {
        let disk = HeldWrites<Conversation>()
        let subject = try await makeTestSubject(disk: disk)
        let remote = garden.updating(title: "From the other device").modified(at: Date(timeIntervalSince1970: 5_000))

        let received = Task { try await subject.applyRemote(remote) }
        await disk.waitUntilHeld(1)
        let tagged = Task { try await subject.addTags("plants", to: garden.id) }
        await settle(disk, short: 2)
        await finish(2, on: disk)
        try await received.value
        try await tagged.value

        let kept = try #require(subject.conversation(for: garden.id))
        #expect(kept.title == "From the other device" && kept.tags == ["plants"])
        #expect(await disk.written.last == kept)
    }

    @Test(.timeLimit(.minutes(5)))
    func `a tag given to one chat while another device's deleted project lets its chats go one by one is kept`() async throws {
        let project = Project.ID(UUID())
        let disk = HeldWrites<Conversation>()
        let stored = [boat, garden].map { $0.updating(project: ProjectMembership(project)) }
        let subject = ConversationStore(
            provider: ConversationDataProvider(loadAll: { stored }, save: { await disk.write($0) }, delete: { _ in }, deleteAll: {})
        )
        try await subject.load()

        let released = Task { try await subject.releaseRemote(from: project) }
        await disk.waitUntilHeld(1)
        // The first chat is being written; the second, whose turn has not come, is tagged.
        let tagged = Task { try await subject.addTags("plants", to: garden.id) }
        await disk.waitUntilHeld(2)
        await finish(3, on: disk)
        try await released.value
        try await tagged.value

        let kept = try #require(subject.conversation(for: garden.id))
        #expect(kept.tags == ["plants"] && kept.projectID == nil)
        #expect(await disk.written.last { $0.id == garden.id } == kept)
    }

    @Test(.timeLimit(.minutes(5)))
    func `a write that fails does not undo a later change of the same chat`() async throws {
        struct DiskFull: Error {}
        let disk = HeldWrites<Conversation>()
        let stored = [garden]
        let subject = ConversationStore(provider: ConversationDataProvider(
            loadAll: { stored },
            save: {
                await disk.write($0)
                if $0.title == "Garden" { throw DiskFull() }
            },
            delete: { _ in },
            deleteAll: {}
        ))
        try await subject.load()

        let failing = Task { try await subject.addTags("plants", to: garden.id) }
        await disk.waitUntilHeld(1)
        let later = Task { try await subject.rename(garden.id, to: "Beds") }
        await settle(disk, short: 2)
        await finish(2, on: disk)
        await #expect(throws: DiskFull.self) { try await failing.value }
        try await later.value

        let kept = try #require(subject.conversation(for: garden.id))
        // The later change was made to the chat as tagged, so its write holds both.
        #expect(kept.title == "Beds" && kept.tags == ["plants"])
        #expect(await disk.written.last == kept)
    }
}
