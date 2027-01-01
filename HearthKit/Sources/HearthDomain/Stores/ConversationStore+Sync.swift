import Foundation

// Changes that arrive from another device. They are written as they came, stamps included, and sync is not told
// of them, since they are already on the hub.
public extension ConversationStore {
    /// Puts a conversation from another device in the list, in its place by date, replacing any copy held.
    /// A private chat of this device is never replaced.
    ///
    /// The list is changed before the file is written, so a tag, a pin or a title given meanwhile is given to the
    /// copy that arrived and written after it, rather than to the one it replaces.
    func applyRemote(_ conversation: Conversation) async throws {
        if self.conversation(for: conversation.id)?.isPrivate == true {
            return
        }
        try await provider.write(conversation, into: \.conversations, of: self, in: writeOrder) { others, item in
            var list = others
            list.insert(item, at: list.firstIndex { $0.updatedAt < item.updatedAt } ?? list.count)
            return list
        }
    }

    /// Removes a conversation another device deleted. One not held, or a private one, is left alone.
    func deleteRemote(_ id: Conversation.ID) async throws {
        guard let conversation = conversation(for: id), !conversation.isPrivate else {
            return
        }
        try await provider.remove(id, from: \.conversations, of: self, in: writeOrder)
    }

    /// Takes every conversation out of a project another device deleted, without counting it as a change here:
    /// the device that deleted the project sends its own changes to those chats.
    ///
    /// Each is looked up again as its turn comes, since it may have been changed while those before it were written.
    func releaseRemote(from projectID: Project.ID) async throws {
        for id in conversations.filter({ $0.projectID == projectID }).map(\.id) {
            guard let conversation = conversation(for: id), conversation.projectID == projectID else {
                continue
            }
            try await writeInPlace(conversation.updating(project: .noProject))
        }
    }
}
