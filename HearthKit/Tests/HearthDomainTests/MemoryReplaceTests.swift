import Foundation
@testable import HearthDomain
import Testing

/// A tidying the user approved, made by the store in one change: all of it or none.
@MainActor
struct MemoryReplaceTests {
    /// A list as full as it may be.
    private static let full = (1...MemoryLedger.maximumCount).map { "Fact \($0)." }

    /// A store holding the given notes as a model saved them.
    ///
    /// - Parameter unwritable: A note that cannot be written: saving a list that holds it fails, as a full disk would.
    private func makeTestSubject(notes: [String], failingToWrite unwritable: String? = nil) async -> MemoryStore {
        let subject = MemoryStore(provider: MemoryDataProvider(load: { [] }, save: { memories in
            if memories.contains(where: { $0.text == unwritable }) {
                throw CocoaError(.fileWriteOutOfSpace)
            }
        }))
        for note in notes {
            await subject.apply(.save(note), isFromUser: false)
        }
        return subject
    }

    /// Brings three more memories in as sync does, which is how a full list comes to hold more than its limit.
    private func syncThreeMore(into store: MemoryStore) async throws {
        for number in 51...53 {
            let memory = Memory(id: Memory.ID("r\(number)"), text: "Fact \(number).", isFromUser: false, createdAt: .now, updatedAt: .now)
            try await store.applyRemote(memory)
        }
    }

    @Test func `what is marked goes and what is new is added as the user's own, in one write that sync hears of`() async {
        let subject = await makeTestSubject(notes: ["Likes tea.", "Has a dog.", "Likes green tea."])
        let held = subject.memories
        var changes: [SyncLocalChangeKind] = []
        subject.onLocalChange = { changes.append($0) }

        let isMade = await subject.replace(removing: [held[0], held[2]], adding: ["Likes tea, green above all."])

        #expect(isMade)
        #expect(subject.memories.map(\.text) == ["Has a dog.", "Likes tea, green above all."])
        #expect(subject.memories.map(\.isFromUser) == [false, true])
        #expect(subject.memories.map(\.id.rawValue) == ["m2", "m4"])
        #expect(changes.count == 3)
    }

    @Test func `a new note that cannot be written leaves every memory as it was, with the list full or not`() async {
        let few = await makeTestSubject(notes: ["Likes tea.", "Likes green tea."], failingToWrite: "Likes tea, green above all.")
        let full = await makeTestSubject(notes: Self.full, failingToWrite: "Facts 1 and 2.")
        let heldFew = few.memories
        let heldFull = full.memories

        let isFewMade = await few.replace(removing: heldFew, adding: ["Likes tea, green above all."])
        let isFullMade = await full.replace(removing: Array(heldFull.prefix(2)), adding: ["Facts 1 and 2."])

        #expect(!isFewMade && few.memories == heldFew)
        #expect(!isFullMade && full.memories == heldFull)
    }

    @Test func `a full list takes a new note in place of the ones marked`() async {
        let subject = await makeTestSubject(notes: Self.full)

        let isMade = await subject.replace(removing: Array(subject.memories.prefix(2)), adding: ["Facts 1 and 2."])

        #expect(isMade)
        #expect(subject.memories.map(\.text) == Array(Self.full.dropFirst(2)) + ["Facts 1 and 2."])
    }

    @Test func `a list sync has filled past its limit is tidied so long as it ends no longer than it began`() async throws {
        let subject = await makeTestSubject(notes: Self.full)
        try await syncThreeMore(into: subject)
        let held = subject.memories

        let isGrown = await subject.replace(removing: [], adding: ["Fact 54."])
        #expect(held.count == 53 && !isGrown && subject.memories == held)

        let isMade = await subject.replace(removing: Array(held.prefix(2)), adding: ["Facts 1 and 2."])
        #expect(isMade)
        #expect(subject.memories.map(\.text) == held.dropFirst(2).map(\.text) + ["Facts 1 and 2."])
    }

    @Test func `over the limit, a note that cannot be written loses nothing`() async throws {
        let subject = await makeTestSubject(notes: Self.full, failingToWrite: "Facts 1 to 4.")
        try await syncThreeMore(into: subject)
        let held = subject.memories

        let isMade = await subject.replace(removing: Array(held.prefix(4)), adding: ["Facts 1 to 4."])

        #expect(!isMade && subject.memories == held)
    }

    @Test func `a note that only changes a memory's case takes its place, and is not lost as a repeat`() async throws {
        let subject = await makeTestSubject(notes: ["Likes tea.", "Has a dog."])
        let tea = try #require(subject.memories.first)

        let isMade = await subject.replace(removing: [tea], adding: ["Likes TEA."])

        #expect(isMade)
        #expect(subject.memories.map(\.text) == ["Likes TEA.", "Has a dog."])
        #expect(subject.memories.first?.syncID == tea.syncID && subject.memories.first?.id == tea.id)
    }

    @Test func `a memory that changed since it was marked is left alone, and an empty note changes nothing`() async throws {
        let subject = await makeTestSubject(notes: ["Likes tea.", "Has a dog."])
        let marked = try #require(subject.memories.first)
        await subject.apply(.update(marked.id, "Likes coffee."), isFromUser: true)
        let held = subject.memories

        let isMade = await subject.replace(removing: [marked], adding: ["Owns a boat."])
        let isEmptyMade = await subject.replace(removing: [], adding: ["  "])

        #expect(isMade && !isEmptyMade)
        #expect(subject.memories.map(\.text) == held.map(\.text) + ["Owns a boat."])
    }
}
