import Foundation

/// Makes the changes of a store one after another, each whole before the next begins, in the order they were
/// asked for.
///
/// A change that waits on files being written gives the main actor up while it waits, and another change begun
/// meanwhile would be made across it: a copy from another device that is still being written when the user saves
/// an edit would finish afterwards and write over the edit. Here the edit waits for the copy and is then made to
/// it. `ListWriter` and `ItemWriteOrder` order the writes alone; this orders the whole of each change, for a
/// store whose changes are several writes that belong together.
@MainActor
final class ChangeQueue {
    /// The end of the last change asked for, which the next one waits for.
    private var last: Task<Void, Never>?

    /// Makes the change once every change asked for before it is done, whether it succeeded or not, and gives
    /// back what it gives or throws. A change must not ask for another through the same queue and wait for it.
    func run<Value: Sendable>(_ change: @escaping @MainActor () async throws -> Value) async throws -> Value {
        let previous = last
        let task = Task { @MainActor in
            await previous?.value
            return try await change()
        }
        last = Task { _ = await task.result }
        return try await task.value
    }
}
