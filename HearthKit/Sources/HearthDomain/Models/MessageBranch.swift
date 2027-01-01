import Foundation
import HearthCore

/// Another version of a chat from one point on: the messages that followed that point before the user edited the
/// first of them, set aside so that they can be shown again.
///
/// A branch is never empty, and no message is in both a branch and the thread on screen. `ThreadVersions` makes
/// branches and swaps them with the thread.
public struct MessageBranch: Identifiable, Hashable, Codable, Sendable {
    public typealias ID = Tagged<MessageBranch, UUID>

    public let id: ID
    /// The message the branch follows; `nil` when it takes the place of the chat's very first message.
    public let parentID: Message.ID?
    /// The set-aside messages, in order.
    public let messages: [Message]

    public init(id: ID = ID(UUID()), parentID: Message.ID?, messages: [Message]) {
        self.id = id
        self.parentID = parentID
        self.messages = messages
    }
}
