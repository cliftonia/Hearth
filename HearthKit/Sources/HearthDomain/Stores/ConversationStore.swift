import Foundation
import Observation

/// Every saved conversation, newest first, shared by the chat and the sidebar.
@MainActor
@Observable
public final class ConversationStore {
    public internal(set) var conversations: [Conversation] = [] {
        // The tags in use are counted off the chats, so a count made of other chats is thrown away.
        didSet { tagsInUse = nil }
    }
    /// Told of every change made on this device, for sync. Never told of a private chat, nor of erasing everything.
    @ObservationIgnored public var onLocalChange: (@MainActor (SyncLocalChangeKind) -> Void)?

    let provider: ConversationDataProvider
    /// Has two writes of one chat reach the disk in the order they were asked for, so a rename, a pin, a tag or a
    /// reply saved just after another is never undone on disk by the earlier one arriving late. Every write and
    /// deletion of a chat goes through it.
    let writeOrder = ItemWriteOrder<Conversation.ID>()
    let clock: @MainActor () -> Date
    /// The tags in use as last counted (`tags`); `nil` once the chats have changed since.
    @ObservationIgnored var tagsInUse: [TagCount]?
    /// How often the tags in use have been counted off the chats, for a test to see that drawing does not.
    @ObservationIgnored private(set) var tagCountings = 0

    /// - Parameter clock: The time changes are stamped with.
    public init(provider: ConversationDataProvider, clock: @escaping @MainActor () -> Date = { Date() }) {
        self.provider = provider
        self.clock = clock
    }

    /// Reads every conversation from disk, most recently active first.
    public func load() async throws {
        conversations = try await provider.loadAll().sorted { $0.updatedAt > $1.updatedAt }
    }

    public func conversation(for id: Conversation.ID) -> Conversation? {
        conversations.first { $0.id == id }
    }

    /// Puts the conversation at the top of the list and writes it to disk.
    ///
    /// Whether it is pinned, which project it is in and which tags it carries are the store's to decide once it has
    /// been saved, so a copy edited elsewhere cannot undo a pin, a move or a tag. A conversation saved for the first
    /// time keeps the project it was begun in. If the write fails the list goes back to what is on disk, and the error is passed on.
    public func save(_ conversation: Conversation) async throws {
        let previous = self.conversation(for: conversation.id)
        let saved = conversation.updating(isPinned: previous?.isPinned, project: previous.map { ProjectMembership($0.projectID) }, tags: previous?.tags)
            .modified(at: SyncClock.stamp(now: clock(), after: previous?.modifiedAt))
        try await provider.write(saved, into: \.conversations, of: self, in: writeOrder) { others, item in [item] + others }
        report(.changed(.conversation(saved.id)), for: saved)
    }

    /// Pins or unpins a conversation without counting it as activity: its place by date is unchanged.
    public func setPinned(_ isPinned: Bool, for id: Conversation.ID) async throws {
        try await replace(id) { $0.updating(isPinned: isPinned) }
    }

    /// Gives a conversation a new title, leaving its place by date unchanged.
    public func rename(_ id: Conversation.ID, to title: String) async throws {
        try await replace(id) { $0.updating(title: title) }
    }

    /// Puts a conversation in a project, or takes it out of the one it is in with `nil`, leaving its place by date unchanged.
    public func setProject(_ projectID: Project.ID?, for id: Conversation.ID) async throws {
        try await replace(id) { $0.updating(project: ProjectMembership(projectID)) }
    }

    /// Takes every conversation out of the given project, as when the project is deleted. The conversations are kept.
    ///
    /// Each is written to disk in turn. If one cannot be, it stays in the project, those already written stay out
    /// of it, and the error is passed on.
    public func removeAll(from projectID: Project.ID) async throws {
        for conversation in conversations where conversation.projectID == projectID {
            try await setProject(nil, for: conversation.id)
        }
    }

    /// Changes one conversation where it stands and writes it to disk. An unknown identifier is ignored.
    /// If the write fails the conversation goes back to how it was, and the error is passed on.
    func replace(_ id: Conversation.ID, with change: (Conversation) -> Conversation) async throws {
        guard let previous = conversation(for: id) else {
            return
        }
        let changed = change(previous).modified(at: SyncClock.stamp(now: clock(), after: previous.modifiedAt))
        try await writeInPlace(changed)
        report(.changed(.conversation(id)), for: changed)
    }

    /// Puts a changed conversation where its old copy stands in the list and writes it to disk, as it is given.
    func writeInPlace(_ changed: Conversation) async throws {
        let index = conversations.firstIndex { $0.id == changed.id } ?? 0
        try await provider.write(changed, into: \.conversations, of: self, in: writeOrder) { others, changed in
            var list = others
            list.insert(changed, at: min(index, list.count))
            return list
        }
    }

    /// Keeps a count of the tags in use until the chats next change (`ConversationStore+Tags`).
    func keepTags(_ counted: [TagCount]) {
        tagsInUse = counted
        tagCountings += 1
    }

    /// Tells sync of a change, unless the conversation is private: nothing of a private chat ever leaves the device.
    private func report(_ change: SyncLocalChangeKind, for conversation: Conversation) {
        guard !conversation.isPrivate else {
            return
        }
        onLocalChange?(change)
    }

    /// Removes every conversation from the list and from disk, as when the user erases everything on the device.
    /// Sync is not told: erasing this device deletes nothing anywhere else.
    /// If that cannot be done the list is read again from what is left on disk, and the error is passed on.
    public func deleteAll() async throws {
        try await provider.removeAll(from: \.conversations, of: self, in: writeOrder) { try await self.load() }
    }

    /// Removes a conversation from the list and from disk. If it cannot be removed from disk it stays in the list.
    public func delete(_ id: Conversation.ID) async throws {
        guard let removed = try await provider.remove(id, from: \.conversations, of: self, in: writeOrder) else {
            return
        }
        report(.deleted(.conversation(id), at: SyncClock.stamp(now: clock(), after: removed.modifiedAt)), for: removed)
    }
}
