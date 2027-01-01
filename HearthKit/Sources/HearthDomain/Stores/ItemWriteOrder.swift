import Foundation

/// Keeps the writes of one saved thing in the order they were asked for, for a store that keeps each thing as a
/// file of its own.
///
/// A write is handed to the file system away from the main actor, so of two writes of one chat asked for one
/// after the other, a rename and then a tag say, the second could reach the disk first and the first then leave
/// the older copy there. Here each write of an identifier waits for the one asked for before it, whether that
/// one succeeded or not. Writes of different identifiers do not wait for each other. `ListWriter` does the same
/// for the stores that keep a whole list as one file.
@MainActor
final class ItemWriteOrder<ID: Hashable & Sendable> {
    /// The last write asked for of each identifier that has one under way, and the number it was given.
    private var lastWrites: [ID: (number: Int, task: Task<Void, any Error>)] = [:]
    private var count = 0

    /// How many identifiers have a write under way. None are kept once their writes are done.
    var pendingCount: Int {
        lastWrites.count
    }

    /// Does the write once every write of the same identifier asked for before it is done, and passes on what
    /// it throws.
    func run(_ id: ID, _ write: @escaping @Sendable () async throws -> Void) async throws {
        let previous = lastWrites[id]?.task
        count += 1
        let number = count
        let task = Task {
            _ = await previous?.result
            try await write()
        }
        lastWrites[id] = (number, task)
        let result = await task.result
        // Forgotten unless a later write of the same identifier now waits behind this one.
        if lastWrites[id]?.number == number {
            lastWrites[id] = nil
        }
        try result.get()
    }

    /// Does the work once every write under way is done, whatever it is of: for removing everything at once.
    func runAfterAll(_ work: @escaping @Sendable () async throws -> Void) async throws {
        for write in lastWrites.values.map(\.task) {
            _ = await write.result
        }
        try await work()
    }
}
