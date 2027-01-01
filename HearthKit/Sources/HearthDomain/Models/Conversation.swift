import Foundation
import HearthCore

/// A chat with a model, as it is saved and listed.
public struct Conversation: Identifiable, Hashable, Codable, Sendable {
    public typealias ID = Tagged<Conversation, UUID>

    public let id: ID
    public private(set) var title: String
    /// The model the conversation is held with, if one has been set.
    public private(set) var modelID: ChatModel.ID?
    /// The thread on screen, in order.
    public private(set) var messages: [Message]
    /// The other versions of the chat: what followed a message before it was edited, set aside so that it can be
    /// shown again (`ThreadVersions`). Empty for a chat in which nothing was ever edited.
    public private(set) var branches: [MessageBranch]
    public private(set) var isPinned: Bool
    /// A private conversation is given no memories and writes none.
    public private(set) var isPrivate: Bool
    /// The project the conversation belongs to; `nil` when it is in none.
    public private(set) var projectID: Project.ID?
    /// The scheduled task whose answer this is, for a chat the hub filed; `nil` for every other chat.
    public let taskID: ScheduledTask.ID?
    /// The role the conversation was given when a persona was chosen for it, as the persona then stood; `nil` for
    /// a chat with none.
    public private(set) var persona: ChatPersona?
    /// Whether the chat was brought in from another service's export. What it holds was not typed here, so it is
    /// not learned from and its replies are not given the memory tools.
    public let isImported: Bool
    /// The labels the user gave the chat, in the order they were added, as `TagRule` allows them: none for most
    /// chats, and never any for a private one.
    public private(set) var tags: [String]
    public let createdAt: Date
    /// When the conversation was last active; the list is ordered by it.
    public private(set) var updatedAt: Date
    /// When anything about the conversation last changed, a rename or a pin included. It is what sync compares to
    /// decide which of two copies is newer, and is stamped by `ConversationStore`, never by the screens.
    public private(set) var modifiedAt: Date

    public init(
        id: ID = ID(UUID()),
        title: String = "",
        modelID: ChatModel.ID? = nil,
        messages: [Message] = [],
        branches: [MessageBranch] = [],
        isPinned: Bool = false,
        isPrivate: Bool = false,
        projectID: Project.ID? = nil,
        taskID: ScheduledTask.ID? = nil,
        persona: ChatPersona? = nil,
        isImported: Bool = false,
        tags: [String] = [],
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        modifiedAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.modelID = modelID
        self.messages = messages
        self.branches = branches
        self.isPinned = isPinned
        self.isPrivate = isPrivate
        self.projectID = projectID
        self.taskID = taskID
        self.persona = persona
        self.isImported = isImported
        self.tags = TagRule.cleaned(tags)
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.modifiedAt = modifiedAt ?? SyncClock.flooredToMillisecond(max(updatedAt, createdAt))
    }

    enum CodingKeys: String, CodingKey {
        case id, title, modelID, messages, branches, isPinned, isPrivate, projectID, taskID, persona, isImported, tags, createdAt, updatedAt, modifiedAt
    }

    /// Conversations saved before pinning, private chats, projects, versions, personas or tags existed carry none of those;
    /// they are read as not pinned, not private, in no project, with no other versions, no persona and no tags. Those saved before sync have
    /// no `modifiedAt`, and take it from when they were last active.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(ID.self, forKey: .id),
            title: try container.decode(String.self, forKey: .title),
            modelID: try container.decodeIfPresent(ChatModel.ID.self, forKey: .modelID),
            messages: try container.decode([Message].self, forKey: .messages),
            branches: try container.decodeIfPresent([MessageBranch].self, forKey: .branches) ?? [],
            isPinned: try container.decodeIfPresent(Bool.self, forKey: .isPinned) ?? false,
            isPrivate: try container.decodeIfPresent(Bool.self, forKey: .isPrivate) ?? false,
            projectID: try container.decodeIfPresent(Project.ID.self, forKey: .projectID),
            taskID: try container.decodeIfPresent(ScheduledTask.ID.self, forKey: .taskID),
            persona: try container.decodeIfPresent(ChatPersona.self, forKey: .persona),
            isImported: try container.decodeIfPresent(Bool.self, forKey: .isImported) ?? false,
            tags: try container.decodeIfPresent([String].self, forKey: .tags) ?? [],
            createdAt: try container.decode(Date.self, forKey: .createdAt),
            updatedAt: try container.decode(Date.self, forKey: .updatedAt),
            modifiedAt: try container.decodeIfPresent(Date.self, forKey: .modifiedAt)
        )
    }

    /// Written as it always was, with the other versions, the persona and the tags left out of a chat that has none,
    /// and the mark of an imported chat left out of one that was not imported.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(title, forKey: .title)
        try container.encodeIfPresent(modelID, forKey: .modelID)
        try container.encode(messages, forKey: .messages)
        try container.encodeIfPresent(branches.isEmpty ? nil : branches, forKey: .branches)
        try container.encode(isPinned, forKey: .isPinned)
        try container.encode(isPrivate, forKey: .isPrivate)
        try container.encodeIfPresent(projectID, forKey: .projectID)
        try container.encodeIfPresent(taskID, forKey: .taskID)
        try container.encodeIfPresent(persona, forKey: .persona)
        try container.encodeIfPresent(isImported ? true : nil, forKey: .isImported)
        try container.encodeIfPresent(tags.isEmpty ? nil : tags, forKey: .tags)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encode(updatedAt, forKey: .updatedAt)
        try container.encode(modifiedAt, forKey: .modifiedAt)
    }

    /// A copy with the given parts replaced; anything left `nil` is kept.
    ///
    /// - Parameter project: Where the copy belongs. Since `nil` already means "keep", taking a conversation out of
    ///   its project is spelled out as `.noProject`, and putting it in one as `.project(id)`.
    public func updating(
        title: String? = nil,
        modelID: ChatModel.ID? = nil,
        messages: [Message]? = nil,
        branches: [MessageBranch]? = nil,
        isPinned: Bool? = nil,
        isPrivate: Bool? = nil,
        project: ProjectMembership? = nil,
        tags: [String]? = nil,
        updatedAt: Date? = nil
    ) -> Conversation {
        var copy = self
        copy.title = title ?? self.title
        copy.modelID = modelID ?? self.modelID
        copy.messages = messages ?? self.messages
        copy.branches = branches ?? self.branches
        copy.isPinned = isPinned ?? self.isPinned
        copy.isPrivate = isPrivate ?? self.isPrivate
        // A membership that was given wins, even when it says "no project"; none given keeps what is there.
        if let project {
            copy.projectID = project.projectID
        }
        copy.tags = tags.map(TagRule.cleaned) ?? self.tags
        copy.updatedAt = updatedAt ?? self.updatedAt
        return copy
    }

    /// A copy that uses the given persona, or none. Spelled out because a `nil` given to `updating` means "leave
    /// it as it is".
    public func withPersona(_ persona: ChatPersona?) -> Conversation {
        var copy = self
        copy.persona = persona
        return copy
    }

    /// A copy marked as changed at the given moment, for sync. Only the store stamps a conversation.
    public func modified(at date: Date) -> Conversation {
        var copy = self
        copy.modifiedAt = date
        return copy
    }

    /// A copy whose message with the same identifier is swapped for the given one.
    public func replacing(_ message: Message) -> Conversation {
        updating(messages: messages.map { $0.id == message.id ? message : $0 })
    }
}
