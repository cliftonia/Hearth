import Foundation

/// Keeps what followed a message when it is edited, as another version of the chat from that point, and swaps such
/// versions with the thread on screen.
///
/// The versions at one point are the message on screen there, with all that follows it, and every branch that
/// hangs from the message before it. They are numbered by when their first message was written, so a version keeps
/// its number whichever of them is on screen. A branch that hangs from a message inside a set-aside version stays
/// in the list untouched, and is offered again when that version returns.
public enum ThreadVersions {
    /// The most versions kept at one point. Making one more drops the oldest of those set aside there.
    public static let maximumCount = 10
    /// The most bytes of pictures and of text read from files held in the versions set aside. Setting one more
    /// aside drops the oldest of them all until the rest fit, so that editing messages with photos does not grow
    /// the chat without end.
    public static let maximumAttachmentBytes = 8 * 1024 * 1024

    /// The chat cut short before the given message, with that message and all after it set aside as a branch.
    /// Called before a message that takes their place is written. A message not in the thread changes nothing.
    public static func settingAside(from messageID: Message.ID, in conversation: Conversation) -> Conversation {
        guard let index = conversation.messages.firstIndex(where: { $0.id == messageID }) else {
            return conversation
        }
        let parentID = index > 0 ? conversation.messages[index - 1].id : nil
        let aside = MessageBranch(parentID: parentID, messages: Array(conversation.messages[index...]))
        // Room is left for the message about to be written. The version just left is the last to be dropped.
        let others = siblings(after: parentID, in: conversation.branches)
        let dropped = others.dropLast(max(0, maximumCount - 2)).map(\.id)
        var kept = removing(Set(dropped), from: conversation.branches)
        // The version just left is never dropped for its size, even when it alone is over the budget.
        while let oldest = kept.first, attachmentBytes(in: kept + [aside]) > maximumAttachmentBytes {
            kept = removing([oldest.id], from: kept)
        }
        return conversation.updating(messages: Array(conversation.messages[..<index]), branches: kept + [aside])
    }

    /// How many bytes of pictures and of text read from files the given versions hold.
    static func attachmentBytes(in branches: [MessageBranch]) -> Int {
        branches.flatMap(\.messages).reduce(0) { total, message in
            total + message.imagesJPEG.reduce(0) { $0 + $1.count } + message.documents.reduce(0) { $0 + $1.text.utf8.count }
        }
    }

    /// Where the given message stands among the versions at its point, counting from zero, and how many there are;
    /// `nil` for a message that is not in the thread. A count of one means there is nothing to step between.
    public static func versions(of messageID: Message.ID, in conversation: Conversation) -> (index: Int, count: Int)? {
        guard let index = conversation.messages.firstIndex(where: { $0.id == messageID }) else {
            return nil
        }
        guard !conversation.branches.isEmpty else {
            return (0, 1)
        }
        let others = siblings(after: index > 0 ? conversation.messages[index - 1].id : nil, in: conversation.branches)
        let shown = conversation.messages[index]
        return (others.count { isOrdered($0.messages[0], before: shown) }, others.count + 1)
    }

    /// The chat showing the version the given number of places on from the one the message belongs to: the thread
    /// from that message on is set aside, and the chosen branch takes its place. A place outside the versions, or
    /// a message not in the thread, changes nothing.
    public static func switching(at messageID: Message.ID, by offset: Int, in conversation: Conversation) -> Conversation {
        guard offset != 0, let index = conversation.messages.firstIndex(where: { $0.id == messageID }),
              let place = versions(of: messageID, in: conversation) else {
            return conversation
        }
        let parentID = index > 0 ? conversation.messages[index - 1].id : nil
        let others = siblings(after: parentID, in: conversation.branches)
        // The others are in order without the shown version, which stands at `place.index` among them all.
        let target = place.index + offset
        guard target >= 0, target < place.count else {
            return conversation
        }
        let chosen = others[target > place.index ? target - 1 : target]
        let aside = MessageBranch(parentID: parentID, messages: Array(conversation.messages[index...]))
        return conversation.updating(
            messages: Array(conversation.messages[..<index]) + chosen.messages,
            branches: conversation.branches.filter { $0.id != chosen.id } + [aside]
        )
    }

    /// The branches that hang from the given message, oldest first. One with no messages, which nothing here
    /// makes, is passed over.
    private static func siblings(after parentID: Message.ID?, in branches: [MessageBranch]) -> [MessageBranch] {
        branches.filter { $0.parentID == parentID && !$0.messages.isEmpty }
            .sorted { isOrdered($0.messages[0], before: $1.messages[0]) }
    }

    /// Whether the version beginning with the first message is numbered before the one beginning with the second:
    /// the older first, and of two written at the same moment the one with the lower identifier.
    private static func isOrdered(_ first: Message, before second: Message) -> Bool {
        if first.createdAt != second.createdAt {
            return first.createdAt < second.createdAt
        }
        return first.id.rawValue.uuidString < second.id.rawValue.uuidString
    }

    /// The branches without the given ones, and without any that hung from a message inside one that was removed,
    /// however deep, so that none is left that could never be reached.
    private static func removing(_ ids: Set<MessageBranch.ID>, from branches: [MessageBranch]) -> [MessageBranch] {
        var kept = branches
        var removed = kept.filter { ids.contains($0.id) }
        while !removed.isEmpty {
            let gone = Set(removed.map(\.id))
            let orphaned = Set(removed.flatMap(\.messages).map(\.id))
            kept.removeAll { gone.contains($0.id) }
            removed = kept.filter { branch in branch.parentID.map(orphaned.contains) ?? false }
        }
        return kept
    }
}
