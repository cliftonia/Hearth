import Foundation
import Observation

/// What is remembered about the user, shared by the chat and the settings.
@MainActor
@Observable
public final class MemoryStore {
    public private(set) var memories: [Memory] = []
    /// Told of every change made on this device, for sync. Not told of erasing everything.
    @ObservationIgnored public var onLocalChange: (@MainActor (SyncLocalChangeKind) -> Void)?

    private let provider: MemoryDataProvider
    private let ledger = MemoryLedger()
    private let clock: @MainActor () -> Date
    /// The last write asked for, which the next one waits behind.
    @ObservationIgnored private var lastWrite: Task<Void, any Error>?

    /// - Parameter clock: The time changes are stamped with.
    public init(provider: MemoryDataProvider, clock: @escaping @MainActor () -> Date = { Date() }) {
        self.provider = provider
        self.clock = clock
    }

    public func load() async throws {
        memories = try await provider.load()
    }

    /// Applies a change and writes it to disk. A change that could not be written is undone and reported as refused.
    @discardableResult
    public func apply(_ request: MemoryRequest, isFromUser: Bool) async -> MemoryOutcome {
        let before = memories
        let result = ledger.applying(request, to: memories, isFromUser: isFromUser, now: clock())
        guard result.memories != before else {
            return result.outcome
        }
        let after = stamped(result.memories, before: before)
        memories = after
        do {
            try await write(after)
        } catch {
            memories = before
            return .refused(.notStored)
        }
        report(from: before, to: after)
        return result.outcome
    }

    /// Forgets everything, as the user asks in the settings; each memory's deletion reaches the other devices.
    /// If that cannot be written, the memories are put back and the error is thrown.
    public func clear() async throws {
        let before = memories
        try await eraseAll()
        report(from: before, to: [])
    }

    /// Forgets everything on this device only, as when the user erases everything; sync is not told.
    /// If that cannot be written, the memories are put back and the error is thrown.
    public func eraseAll() async throws {
        let before = memories
        memories = []
        do {
            try await write([])
        } catch {
            memories = before
            throw error
        }
    }

    // MARK: From another device

    /// Keeps a memory from another device, written as it came, stamp included. A memory already held keeps its
    /// handle; a new one is given the next free handle on this device.
    ///
    /// Two devices used apart may each have remembered the same fact. Then only one is kept, which every device
    /// works out alike: the one the user wrote, if only one of them is, so that what the user wrote stays theirs to
    /// change; otherwise the one whose identifier sorts first. The other is passed over if it is the one arriving,
    /// and forgotten as a deletion sync hears of if it is the one held.
    public func applyRemote(_ memory: Memory) async throws {
        let existing = memories.first { $0.syncID == memory.syncID }
        let twin = existing == nil ? memories.first { ledger.isSameFact($0.text, memory.text) } : nil
        if let twin, Self.keeps(twin, over: memory) {
            return
        }
        let memories = memories.filter { $0.syncID != twin?.syncID }
        let handle = existing?.id ?? twin?.id ?? ledger.nextID(after: memories)
        let kept = Memory(
            id: handle, text: memory.text, isFromUser: memory.isFromUser, createdAt: memory.createdAt, updatedAt: memory.updatedAt, syncID: memory.syncID
        )
        let after = existing == nil ? memories + [kept] : memories.map { $0.syncID == memory.syncID ? kept : $0 }
        try await keep(after)
        if let twin {
            onLocalChange?(.deleted(.memory(twin.syncID), at: SyncClock.stamp(now: clock(), after: twin.updatedAt)))
        }
    }

    /// Whether the memory held is the one kept when another arrives saying the same thing.
    private static func keeps(_ held: Memory, over arriving: Memory) -> Bool {
        if held.isFromUser != arriving.isFromUser {
            return held.isFromUser
        }
        return held.syncID.uuidString < arriving.syncID.uuidString
    }

    /// Forgets a memory another device deleted. One not held is no change.
    public func deleteRemote(_ syncID: UUID) async throws {
        guard memories.contains(where: { $0.syncID == syncID }) else {
            return
        }
        try await keep(memories.filter { $0.syncID != syncID })
    }

    /// Takes the list as it now is and writes it, undoing the change if it cannot be written. The list changes
    /// before the write is waited for, so that a memory saved on this device meanwhile is added to it, not lost.
    private func keep(_ after: [Memory]) async throws {
        let before = memories
        memories = after
        do {
            try await write(after)
        } catch {
            memories = before
            throw error
        }
    }

    /// Writes the list to disk once every write asked for before it is done. Two changes can be under way at once,
    /// as when sync brings a memory in while another is saved here, and each writes the whole list: written in the
    /// order they were asked for, the last list is the one left on disk.
    private func write(_ memories: [Memory]) async throws {
        let previous = lastWrite
        let provider = provider
        let write = Task {
            _ = await previous?.result
            try await provider.save(memories)
        }
        lastWrite = write
        try await write.value
    }

    // MARK: Sync stamps

    /// The memories with each one the ledger changed stamped after the version it replaced, so a change made here
    /// is always later than what it changed, whatever another device's clock said.
    private func stamped(_ memories: [Memory], before: [Memory]) -> [Memory] {
        let previous = Dictionary(before.map { ($0.syncID, $0) }, uniquingKeysWith: { first, _ in first })
        return memories.map { memory in
            guard let old = previous[memory.syncID], old != memory else {
                return memory
            }
            return Memory(
                id: memory.id, text: memory.text, isFromUser: memory.isFromUser, createdAt: memory.createdAt,
                updatedAt: SyncClock.stamp(now: memory.updatedAt, after: old.updatedAt), syncID: memory.syncID
            )
        }
    }

    /// Tells sync which memories were added, changed or forgotten between two lists.
    private func report(from before: [Memory], to after: [Memory]) {
        guard let onLocalChange else {
            return
        }
        let previous = Dictionary(before.map { ($0.syncID, $0) }, uniquingKeysWith: { first, _ in first })
        let remaining = Set(after.map(\.syncID))
        for memory in after where previous[memory.syncID] != memory {
            onLocalChange(.changed(.memory(memory.syncID)))
        }
        for memory in before where !remaining.contains(memory.syncID) {
            onLocalChange(.deleted(.memory(memory.syncID), at: SyncClock.stamp(now: clock(), after: memory.updatedAt)))
        }
    }
}
