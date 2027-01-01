import Foundation

/// Searches the saved chats away from the main actor, keeping what it read of them for as long as they stay the
/// same, so that each letter typed is answered from memory and the chats are read again only once one has changed.
///
/// Reading the chats does not depend on what is searched for, so it is not given up when the search that began it
/// is overtaken: the searches that overlap wait for the one reading. Nothing is written to disk: what was read is
/// kept in memory, and given up when the search is over.
public actor ChatSearchInteractor {
    /// What tells one state of a chat from another without comparing all it holds: the store stamps a chat anew
    /// with every change it saves, a new title and new messages included.
    private struct Stamp: Hashable {
        let id: Conversation.ID
        let modifiedAt: Date
    }

    /// Reads the chats into what is searched. A test counts the readings through it.
    private let read: @Sendable ([Conversation]) -> ChatSearchIndex
    /// What was last read, and the chats it was read from.
    private var index: ChatSearchIndex?
    private var stamps: [Stamp] = []
    /// The reading under way, and the chats it reads.
    private var reading: Task<ChatSearchIndex, Never>?
    private var readingStamps: [Stamp] = []

    public init() {
        read = { ChatSearchIndex(conversations: $0) }
    }

    init(read: @escaping @Sendable ([Conversation]) -> ChatSearchIndex) {
        self.read = read
    }

    /// The chats that answer the query, best first. Nothing if the search was cancelled before the chats had been
    /// read or once they had.
    ///
    /// - Parameters:
    ///   - conversations: Every saved chat, whichever of them are wanted, so that what was read of them serves
    ///     whatever project or tag is looked at next.
    ///   - scope: The project or the tag whose chats alone are wanted.
    public func results(for query: String, in conversations: [Conversation], scope: ChatSearchScope) async -> [ChatSearchResult] {
        guard !Task.isCancelled else {
            return []
        }
        let index = await index(for: conversations)
        guard !Task.isCancelled else {
            return []
        }
        return index.results(for: query, in: scope) { Task.isCancelled }
    }

    /// Gives up what was read of the chats, as when nothing is being searched for any longer. A reading under way
    /// still answers the searches waiting for it, and is then let go.
    public func forget() {
        index = nil
        stamps = []
        reading = nil
        readingStamps = []
    }

    /// What was read of the chats as they now stand: what is kept, the reading under way, or a new reading.
    private func index(for conversations: [Conversation]) async -> ChatSearchIndex {
        let current = conversations.map { Stamp(id: $0.id, modifiedAt: $0.modifiedAt) }
        if let index, current == stamps {
            return index
        }
        if let reading, current == readingStamps {
            return await reading.value
        }
        // A task of its own, which the search that began it cannot cancel.
        let task = Task.detached(priority: .userInitiated) { [read] in read(conversations) }
        reading = task
        readingStamps = current
        let built = await task.value
        // Kept unless the chats changed, or everything was given up, while they were being read.
        if reading == task {
            index = built
            stamps = current
            reading = nil
            readingStamps = []
        }
        return built
    }
}
