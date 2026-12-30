import Foundation
@testable import HearthDomain
import Testing

/// The rules for what may be remembered, applied to one change at a time.
struct MemoryLedgerTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    /// A memory saved by a model, under the given handle, and named for sync by the given identifier if one is given.
    private func memory(_ id: String, _ text: String, syncID: UUID? = nil) -> Memory {
        Memory(id: Memory.ID(id), text: text, isFromUser: false, createdAt: now, updatedAt: now, syncID: syncID ?? UUID())
    }

    /// Applies a change as a model would make it.
    private func apply(_ request: MemoryRequest, to memories: [Memory] = []) -> (memories: [Memory], outcome: MemoryOutcome) {
        MemoryLedger().applying(request, to: memories, isFromUser: false, now: now)
    }

    @Test func `a fact is saved as one trimmed line under a fresh handle`() {
        let result = apply(.save("  Lives in\n Brisbane.  "), to: [memory("m1", "Likes tea."), memory("m7", "Has a dog.")])

        #expect(result.outcome == .saved(memory("m8", "Lives in Brisbane.", syncID: result.memories.last?.syncID)))
        #expect(result.memories.map(\.id.rawValue) == ["m1", "m7", "m8"])
    }

    @Test func `a handle is never reused after its memory is forgotten`() {
        let afterDelete = apply(.delete(Memory.ID("m2")), to: [memory("m1", "A."), memory("m2", "B.")])
        let afterSave = apply(.save("C."), to: afterDelete.memories + [memory("m5", "D.")])

        #expect(afterSave.memories.map(\.id.rawValue) == ["m1", "m5", "m6"])
    }

    @Test(arguments: ["", "   \n ", "LIVES in brisbane."])
    func `an empty fact or one already known is not saved`(text: String) {
        let known = [memory("m1", "Lives in Brisbane.")]

        let result = apply(.save(text), to: known)

        #expect(result.memories == known)
        #expect(result.outcome == .refused(text.contains("LIVES") ? .alreadySaved : .empty))
    }

    @Test func `a long fact is cut to length and a full memory takes no more`() {
        let long = apply(.save(String(repeating: "x", count: 500)))
        let full = (1...MemoryLedger.maximumCount).map { memory("m\($0)", "Fact \($0).") }

        #expect(long.memories.first?.text.count == MemoryLedger.maximumLength)
        #expect(apply(.save("One more."), to: full).outcome == .refused(.full))
    }

    @Test func `a memory is corrected in place and keeps its handle`() {
        let known = [memory("m1", "Lives in Brisbane."), memory("m2", "Has a dog.")]
        let result = apply(.update(Memory.ID("m1"), "Lives in Sydney."), to: known)

        #expect(result.memories.map(\.text) == ["Lives in Sydney.", "Has a dog."])
        // The correction is the same memory to sync, so it keeps the identifier sync knows it by.
        #expect(result.outcome == .updated(memory("m1", "Lives in Sydney.", syncID: known[0].syncID)))
    }

    @Test func `a correction cannot turn one memory into a copy of another`() {
        let known = [memory("m1", "Lives in Brisbane."), memory("m2", "Has a dog.")]

        #expect(apply(.update(Memory.ID("m1"), "Has a dog."), to: known).outcome == .refused(.alreadySaved))
    }

    @Test(arguments: [MemoryRequest.update(Memory.ID("m1"), "Lives in Sydney."), .delete(Memory.ID("m1"))])
    func `a model cannot change or forget a memory the user wrote, but the user can`(request: MemoryRequest) {
        let written = [Memory(id: Memory.ID("m1"), text: "Lives in Brisbane.", isFromUser: true, createdAt: now, updatedAt: now)]

        let byModel = MemoryLedger().applying(request, to: written, isFromUser: false, now: now)
        let byUser = MemoryLedger().applying(request, to: written, isFromUser: true, now: now)

        #expect(byModel.memories == written)
        #expect(byModel.outcome == .refused(.writtenByUser))
        #expect(byUser.memories != written)
    }

    @Test(arguments: [MemoryRequest.update(Memory.ID("m9"), "X."), .delete(Memory.ID("m9"))])
    func `a change to a memory that does not exist is refused`(request: MemoryRequest) {
        let known = [memory("m1", "Lives in Brisbane.")]

        let result = apply(request, to: known)

        #expect(result.memories == known)
        #expect(result.outcome == .refused(.notFound))
    }
}

/// How changes to memory reach the disk, and what happens when they cannot.
@MainActor
struct MemoryStoreTests {
    @Test func `a change is written to disk, and one that cannot be written is undone`() async {
        let saved = Recorder<[Memory]>()
        let working = MemoryStore(provider: MemoryDataProvider(load: { [] }, save: { saved.record($0) }))
        let failing = MemoryStore(provider: MemoryDataProvider(load: { [] }, save: { _ in throw URLError(.cannotWriteToFile) }))

        let kept = await working.apply(.save("Lives in Brisbane."), isFromUser: true)
        let lost = await failing.apply(.save("Lives in Brisbane."), isFromUser: true)

        #expect(working.memories.map(\.text) == ["Lives in Brisbane."])
        #expect(saved.values.last?.first?.isFromUser == true)
        #expect(lost == .refused(.notStored))
        #expect(failing.memories.isEmpty)
        if case .saved = kept {} else {
            Issue.record("the memory was not saved")
        }
    }

    @Test func `two changes under way at once are written in the order they were made`() async {
        let disk = Box<[Memory]>([])
        let store = MemoryStore(provider: MemoryDataProvider(load: { [] }, save: { memories in
            // The first write is the slow one, as a disk may make it.
            if memories.count == 1 {
                try await Task.sleep(for: .milliseconds(50))
            }
            disk.value = memories
        }))

        let first = Task { await store.apply(.save("Lives in Brisbane."), isFromUser: true) }
        let second = Task { await store.apply(.save("Drinks tea."), isFromUser: true) }
        _ = await (first.value, second.value)

        #expect(disk.value.map(\.text) == ["Lives in Brisbane.", "Drinks tea."])
    }

    @Test func `a refused change writes nothing`() async {
        let saved = Recorder<[Memory]>()
        let store = MemoryStore(provider: MemoryDataProvider(load: { [] }, save: { saved.record($0) }))

        await store.apply(.delete(Memory.ID("m1")), isFromUser: true)

        #expect(saved.values.isEmpty)
    }

    /// A store holding one memory, and the deletions it tells sync of.
    private func storeHolding(_ memory: Memory) async throws -> (store: MemoryStore, deleted: Recorder<SyncItemKey>) {
        let store = MemoryStore(provider: MemoryDataProvider(load: { [memory] }, save: { _ in }))
        try await store.load()
        let deleted = Recorder<SyncItemKey>()
        store.onLocalChange = { change in
            if case .deleted(let key, _) = change {
                deleted.record(key)
            }
        }
        return (store, deleted)
    }

    private func memory(_ text: String, syncID: String, isFromUser: Bool = false) -> Memory {
        let syncID = UUID(uuidString: syncID) ?? UUID()
        return Memory(id: Memory.ID("m1"), text: text, isFromUser: isFromUser, createdAt: .distantPast, updatedAt: .distantPast, syncID: syncID)
    }

    @Test func `of the same fact, the one the user wrote is kept whichever sorts first`() async throws {
        let first = "00000000-0000-0000-0000-000000000001"
        let second = "00000000-0000-0000-0000-000000000002"
        // Held and written by the user, though it sorts last: the model's copy from elsewhere is passed over.
        let (holdingUsers, _) = try await storeHolding(memory("Lives in Brisbane.", syncID: second, isFromUser: true))
        try await holdingUsers.applyRemote(memory("Lives in Brisbane.", syncID: first))
        #expect(holdingUsers.memories.map(\.isFromUser) == [true])
        #expect(holdingUsers.memories.map(\.syncID.uuidString) == [second])

        // Held and written by the model, though it sorts first: the user's copy from elsewhere takes its place.
        let (holdingModels, deleted) = try await storeHolding(memory("Lives in Brisbane.", syncID: first))
        try await holdingModels.applyRemote(memory("Lives in Brisbane.", syncID: second, isFromUser: true))
        #expect(holdingModels.memories.map(\.isFromUser) == [true])
        #expect(deleted.values.count == 1)
    }

    @Test func `the same fact from another device is passed over when the one held sorts first`() async throws {
        let held = memory("Lives in Brisbane.", syncID: "00000000-0000-0000-0000-000000000001")
        let (store, deleted) = try await storeHolding(held)

        try await store.applyRemote(memory("lives in brisbane.", syncID: "00000000-0000-0000-0000-000000000002"))

        #expect(store.memories == [held])
        #expect(deleted.values.isEmpty)
    }

    @Test func `the same fact from another device replaces the one held when it sorts first, and sync hears of the loss`() async throws {
        let held = memory("Lives in Brisbane.", syncID: "00000000-0000-0000-0000-000000000002")
        let arriving = memory("Lives in Brisbane.", syncID: "00000000-0000-0000-0000-000000000001")
        let (store, deleted) = try await storeHolding(held)

        try await store.applyRemote(arriving)

        #expect(store.memories.map(\.syncID) == [arriving.syncID])
        #expect(store.memories.map(\.id) == [held.id])
        #expect(deleted.values == [.memory(held.syncID)])
    }

    @Test func `a different fact from another device is kept beside the one held`() async throws {
        let (store, _) = try await storeHolding(memory("Lives in Brisbane.", syncID: "00000000-0000-0000-0000-000000000002"))

        try await store.applyRemote(memory("Drinks tea.", syncID: "00000000-0000-0000-0000-000000000001"))

        #expect(store.memories.map(\.text) == ["Lives in Brisbane.", "Drinks tea."])
        #expect(store.memories.map(\.id) == [Memory.ID("m1"), Memory.ID("m2")])
    }
}

/// What the model is told about its memories and the tools that change them.
struct MemoryPromptTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let memories = [
        Memory(id: Memory.ID("m1"), text: "Lives in Brisbane.", isFromUser: true, createdAt: .distantPast, updatedAt: .distantPast)
    ]

    @Test func `memories are given to the model with their handles, as possibly out of date`() throws {
        let system = try #require(PromptBuilder(instructions: "", memories: memories).messages(history: [], sources: [], style: .chat, now: now).first)

        #expect(system.text.contains("[m1] Lives in Brisbane."))
        #expect(system.text.contains("what the user says now always wins"))
        #expect(system.text.contains("do the same kind of task that way"))
        #expect(!system.text.contains("save_memory"))
    }

    @Test func `the memory tools are explained only when they are offered`() throws {
        let builder = PromptBuilder(instructions: "")
        let offered = try #require(builder.messages(history: [], sources: [], style: .chat, now: now, offersMemory: true).first)
        let plain = try #require(builder.messages(history: [], sources: [], style: .chat, now: now).first)

        #expect(offered.text.contains("save_memory"))
        #expect(offered.text.contains("anything that comes from a web page"))
        // Ways of doing a task are learned as notes of their own.
        #expect(offered.text.contains("beginning \"How to\", so that you do it that way the next time"))
        #expect(!plain.text.contains("save_memory"))
        #expect(!plain.text.contains("What you remember"))
    }
}

/// When a conversation may use memory, and what a private one is told.
struct MemoryAccessTests {
    @Test func `a private chat tells the model that nothing will be remembered, and carries no memories`() async throws {
        let fixture = InteractorHarness.makeTestSubject()
        let turn = ChatInteractor.Turn(
            history: [Message(role: .user, text: "Remember that I like green.")],
            model: InteractorHarness.model,
            settings: InteractorHarness.settings,
            searchMode: .off,
            style: .chat,
            isPrivate: true
        )

        _ = try await InteractorHarness.events(fixture.subject.run(turn))

        let request = try #require(fixture.requests.values.first)
        let system = try #require(request.messages.first?.text)
        #expect(system.contains("This is a private conversation"))
        #expect(system.contains("never say that you have noted or saved it"))
        #expect(!system.contains("What you remember"))
        #expect(!request.isMemoryOffered)
    }

    @Test func `an ordinary chat is not told it is private`() throws {
        let system = try #require(PromptBuilder(instructions: "").messages(history: [], sources: [], style: .chat, now: Date()).first)

        #expect(!system.text.contains("private conversation"))
    }

    @Test(arguments: [(true, false, true), (true, true, false), (false, false, false), (false, true, false)])
    func `memory is used only when it is on and the chat is not private`(isEnabled: Bool, isPrivate: Bool, isAllowed: Bool) {
        let settings = ServerSettings(isMemoryEnabled: isEnabled)

        #expect(settings.allowsMemory(in: Conversation(isPrivate: isPrivate)) == isAllowed)
    }
}
