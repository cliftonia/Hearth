import Foundation

/// Writes a list that is kept whole, one write after another, for the stores of prompts, personas and memories.
///
/// Two changes can be under way at once, as when sync brings a memory in while another is saved here, and each
/// writes the whole list: written in the order they were asked for, the last list is the one left on disk.
@MainActor
final class ListWriter<Element: Sendable> {
    private let save: @Sendable ([Element]) async throws -> Void
    /// The last write asked for, which the next one waits behind.
    private var lastWrite: Task<Void, any Error>?

    init(save: @escaping @Sendable ([Element]) async throws -> Void) {
        self.save = save
    }

    /// Shows the list as it now is, then writes it, and puts the list back as it was if it cannot be written.
    ///
    /// The list is shown before the write is waited for, so that a change made meanwhile is made to it, not lost.
    ///
    /// - Parameter show: Takes the list for the store to hold: the new one at once, the old one again on failure.
    func keep(_ after: [Element], replacing before: [Element], show: @MainActor ([Element]) -> Void) async throws {
        show(after)
        do {
            try await write(after)
        } catch {
            show(before)
            throw error
        }
    }

    /// Writes the list to disk once every write asked for before it is done.
    private func write(_ list: [Element]) async throws {
        let previous = lastWrite
        let save = save
        let write = Task {
            _ = await previous?.result
            try await save(list)
        }
        lastWrite = write
        try await write.value
    }
}
