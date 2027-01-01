import Foundation

// Chats brought in from another app's export, many at a time.
public extension ConversationStore {
    /// Adds chats read from an export, each in its place by date, and writes them to disk one after another.
    ///
    /// A chat whose identifier is already held is left exactly as it is: nothing here ever replaces a chat. The
    /// list changes once, when all are written, rather than once for each. Sync is told once too: a sync finds
    /// what to send by comparing every chat with what the hub holds, and sends them one at a time, so one word
    /// brings all of them up without thousands of syncs being asked for.
    ///
    /// An import that is given up stops before the next chat is written, so that nothing more comes in once whoever
    /// gave it up has waited for it to end, as erasing everything does.
    ///
    /// - Returns: How many were added.
    /// - Throws: The error of the first chat that could not be written, or `CancellationError` for an import that
    ///   was given up. Those written before it are kept and listed, so trying again carries on from there.
    @discardableResult
    func add(imported list: [Conversation]) async throws -> Int {
        let stamp = SyncClock.stamp(now: clock(), after: nil)
        var added: [Conversation] = []
        var addedIDs = Set<Conversation.ID>()
        var failure: (any Error)?
        for conversation in list where self.conversation(for: conversation.id) == nil && !addedIDs.contains(conversation.id) {
            guard !Task.isCancelled else {
                failure = CancellationError()
                break
            }
            let saved = conversation.modified(at: stamp)
            do {
                try await provider.keep(saved, in: writeOrder)
                added.append(saved)
                addedIDs.insert(saved.id)
            } catch {
                failure = error
                break
            }
        }
        if let last = added.last {
            // The list may have changed while the files were written, so it is read now rather than before.
            conversations = (conversations.filter { !addedIDs.contains($0.id) } + added).sorted { $0.updatedAt > $1.updatedAt }
            onLocalChange?(.changed(.conversation(last.id)))
        }
        if let failure {
            throw failure
        }
        return added.count
    }
}
