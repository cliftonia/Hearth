import Foundation

// The tags chats carry. There is no list of tags beside the chats: the tags in use are read off the chats.
public extension ConversationStore {
    /// Every tag some chat carries, in the order of `TagRule.counts`, each with the number of chats that carry it.
    ///
    /// Counted once for the chats as they stand and kept until they change: the chat list asks several times
    /// each time it is drawn, and at each letter typed into its search.
    var tags: [TagCount] {
        // The chats are read first, so that whoever asks is told when they change, counted afresh or not.
        let chats = conversations
        if let tagsInUse {
            return tagsInUse
        }
        let counted = TagRule.counts(in: chats.map(\.tags))
        keepTags(counted)
        return counted
    }

    /// Adds the tags typed to a chat, as `TagRule.adding` has it: a tag some chat already carries is spelled as it
    /// is there, and nothing is added beyond the most a chat may carry. Like a rename it counts as a change for
    /// sync and leaves the chat's place by date unchanged. A private chat is given none, and typing that adds
    /// nothing writes nothing.
    func addTags(_ text: String, to id: Conversation.ID) async throws {
        guard let conversation = conversation(for: id), !conversation.isPrivate else {
            return
        }
        try await setTags(TagRule.adding(text, to: conversation.tags, inUse: tags.map(\.name)), for: conversation)
    }

    /// Takes a tag from a chat, whatever its case. A tag the chat does not carry changes nothing.
    func removeTag(_ tag: String, from id: Conversation.ID) async throws {
        guard let conversation = conversation(for: id) else {
            return
        }
        try await setTags(TagRule.removing(tag, from: conversation.tags), for: conversation)
    }

    private func setTags(_ tags: [String], for conversation: Conversation) async throws {
        guard tags != conversation.tags else {
            return
        }
        try await replace(conversation.id) { $0.updating(tags: tags) }
    }
}
