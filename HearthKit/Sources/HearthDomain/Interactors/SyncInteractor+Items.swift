import Foundation
import HearthData

// Reading items from the stores, applying received ones to them, and pushing what changed here.
extension SyncInteractor {
    /// How many uploads pass between writes of the journal.
    private static let journalInterval = 25

    // MARK: Push

    /// Sends every local change the hub does not yet hold. Returns how many were too large to send.
    @MainActor
    func push(to url: URL, token: String?) async throws -> Int {
        let busy = Set(stores.conversations.conversations.filter { isBusy($0.id) }.map { SyncItemKey.conversation($0.id) })
        let entries = planner.pushes(local: localItems(), journal: stores.sync.journal, busy: busy)
        var tooLarge = 0
        var adopted = Set<SyncItemKey>()
        for (index, entry) in entries.enumerated() {
            try Task.checkCancellation()
            // Found too large at this very version before: it is not built and weighed again until it changes.
            guard stores.sync.tooLarge[entry.key] != entry.stamp else {
                tooLarge += 1
                continue
            }
            guard let change = try await change(for: entry) else {
                continue
            }
            let result = try await provider.put(url, token, entry.key, change)
            try stopIfHubChanged(from: url)
            switch result {
            case .accepted:
                stores.sync.updateJournal { journal in
                    journal.seen[entry.key] = entry.stamp
                    if entry.isDeletion {
                        journal.tombstones[entry.key] = nil
                    }
                }
            case .conflict(let newer):
                // The hub holds a later version: take it, unless this device has changed the item again since.
                let decision = planner.decide(
                    remote: SyncStamp(date: newer.updatedAt, writer: newer.updatedBy), isDeleted: newer.deleted, local: localState(for: newer) ?? .init()
                )
                if let key = try await carryOut(decision, for: newer) {
                    adopted.insert(key)
                }
            case .tooLarge:
                tooLarge += 1
                stores.sync.tooLarge[entry.key] = entry.stamp
            }
            // Progress is written now and then, and by `sync()` at the end, whether it ends well or not: writing the
            // whole journal after every item made a first sync of thousands of chats slow.
            if (index + 1).isMultiple(of: Self.journalInterval) {
                stores.sync.persistJournal()
            }
        }
        didApplyRemote(adopted)
        logger.info("Pushed \(entries.count, privacy: .public); adopted \(adopted.count, privacy: .public); too large \(tooLarge, privacy: .public)")
        return tooLarge
    }

    /// When each item that may be sent last changed. Private chats are left out here, before anything else.
    @MainActor
    func localItems() -> [SyncItemKey: Date] {
        var items: [SyncItemKey: Date] = [:]
        for conversation in stores.conversations.conversations where !conversation.isPrivate {
            items[.conversation(conversation.id)] = conversation.modifiedAt
        }
        for project in stores.projects.projects {
            items[.project(project.id)] = project.updatedAt
        }
        for memory in stores.memories.memories {
            items[.memory(memory.syncID)] = memory.updatedAt
        }
        for task in stores.tasks.tasks {
            items[.task(task.id)] = task.updatedAt
        }
        return items
    }

    /// The body to send for one entry, built away from the main actor since a chat with pictures is large;
    /// `nil` if the item has gone since the plan was made.
    @MainActor
    private func change(for entry: SyncPlanner.PushEntry) async throws -> SyncPutDTO? {
        guard !entry.isDeletion else {
            return SyncPutDTO(updatedAt: entry.stamp.date, updatedBy: entry.stamp.writer, deleted: true, body: nil)
        }
        let unknown = stores.sync.journal.unknownFields[entry.key]
        let uuid = entry.key.uuid
        let written: JSONValue?
        switch entry.key.kind {
        case .conversation:
            let conversation = uuid.flatMap { stores.conversations.conversation(for: Conversation.ID($0)) }
            guard let conversation, !conversation.isPrivate else {
                return nil
            }
            written = try await Task.detached { try conversation.syncBody() }.value
        case .project:
            written = try (uuid.flatMap { stores.projects.project(for: Project.ID($0)) }).map { try SyncWire.json(from: ProjectBodyDTO(from: $0)) }
        case .memory:
            written = try (stores.memories.memories.first { $0.syncID == uuid }).map { try SyncWire.json(from: MemoryBodyDTO(from: $0)) }
        case .task:
            written = try (uuid.flatMap { stores.tasks.task(for: ScheduledTask.ID($0)) }).map { try SyncWire.json(from: TaskBodyDTO(from: $0)) }
        }
        guard let written else {
            return nil
        }
        let body = unknown.map { $0.merged(into: written) } ?? written
        return SyncPutDTO(updatedAt: entry.stamp.date, updatedBy: entry.stamp.writer, deleted: false, body: body)
    }

    // MARK: Pull

    /// What this device holds of a received item; `nil` for a kind it does not sync or an identifier that is not
    /// a UUID, and for anything that would touch a private chat.
    @MainActor
    func localState(for envelope: SyncEnvelopeDTO) -> SyncPlanner.LocalState? {
        guard let kind = SyncItemKind(rawValue: envelope.kind), let uuid = UUID(uuidString: envelope.id) else {
            return nil
        }
        let key = SyncItemKey(kind: kind, id: envelope.id)
        let journal = stores.sync.journal
        let modifiedAt: Date?
        var isBusy = false
        switch kind {
        case .conversation:
            let conversation = stores.conversations.conversation(for: Conversation.ID(uuid))
            if conversation?.isPrivate == true {
                return nil
            }
            modifiedAt = conversation?.modifiedAt
            isBusy = conversation != nil && self.isBusy(Conversation.ID(uuid))
        case .project:
            modifiedAt = stores.projects.project(for: Project.ID(uuid))?.updatedAt
        case .memory:
            modifiedAt = stores.memories.memories.first { $0.syncID == uuid }?.updatedAt
        case .task:
            modifiedAt = stores.tasks.task(for: ScheduledTask.ID(uuid))?.updatedAt
        }
        let stamp = modifiedAt.map { planner.localStamp(modifiedAt: $0, seen: journal.seen[key], installID: journal.installID) }
        return SyncPlanner.LocalState(stamp: stamp, tombstone: journal.tombstones[key], isBusy: isBusy)
    }

    /// Carries out one decision about a received item and notes it in the journal. Returns the item's key if a
    /// store was changed.
    @MainActor
    func carryOut(_ decision: SyncPlanner.PullDecisionKind, for envelope: SyncEnvelopeDTO) async throws -> SyncItemKey? {
        guard let kind = SyncItemKind(rawValue: envelope.kind), let uuid = UUID(uuidString: envelope.id) else {
            return nil
        }
        let key = SyncItemKey(kind: kind, id: envelope.id)
        let stamp = SyncStamp(date: envelope.updatedAt, writer: envelope.updatedBy)
        switch decision {
        case .later:
            return nil
        case .keepLocal:
            try await keepHubRun(from: envelope, key: key)
            stores.sync.updateJournal { $0.seen[key] = stamp }
            return nil
        case .nothing:
            stores.sync.updateJournal { journal in
                journal.seen[key] = stamp
                if envelope.deleted {
                    journal.tombstones[key] = nil
                }
            }
            return nil
        case .delete:
            try await delete(kind, uuid: uuid)
            stores.sync.updateJournal { journal in
                journal.seen[key] = stamp
                journal.tombstones[key] = nil
                journal.unknownFields[key] = nil
            }
            return key
        case .apply:
            return try await apply(envelope, key: key, uuid: uuid) ? key : nil
        }
    }

    /// Keeps the run a received task records when this device's copy is kept over it.
    ///
    /// When a task last ran is the hub's to write, yet it travels in the task's body. A copy changed here before
    /// the run was pulled would otherwise be sent back with the run before it, and the hub would run the task again.
    @MainActor
    private func keepHubRun(from envelope: SyncEnvelopeDTO, key: SyncItemKey) async throws {
        guard key.kind == .task, !envelope.deleted, let uuid = key.uuid, let body = envelope.body,
              let run = try? SyncWire.decode(TaskRunDTO.self, from: body), let lastRunAt = run.lastRunAt else {
            return
        }
        let ranAt = Date(timeIntervalSince1970: lastRunAt)
        try await stores.tasks.keepRun(at: ranAt, failed: run.lastRunFailed ?? false, for: ScheduledTask.ID(uuid))
    }

    @MainActor
    private func delete(_ kind: SyncItemKind, uuid: UUID) async throws {
        switch kind {
        case .conversation:
            try await stores.conversations.deleteRemote(Conversation.ID(uuid))
        case .project:
            try await stores.conversations.releaseRemote(from: Project.ID(uuid))
            try await stores.projects.deleteRemote(Project.ID(uuid))
        case .memory:
            try await stores.memories.deleteRemote(uuid)
        case .task:
            try await stores.tasks.deleteRemote(ScheduledTask.ID(uuid))
        }
    }

    /// Writes a received item through its store. A body this app cannot read is passed over and left out of the
    /// journal, so the local copy is neither replaced nor sent over it; the reason is logged. Reading takes time,
    /// so the item is weighed once more before it is written: a copy changed, or begun to be written, while the
    /// received one was read is left as it is.
    @MainActor
    private func apply(_ envelope: SyncEnvelopeDTO, key: SyncItemKey, uuid: UUID) async throws -> Bool {
        let body = envelope.body ?? .object([:])
        let item: ReceivedItem
        do {
            item = try await Task.detached { try ReceivedItem(kind: key.kind, uuid: uuid, body: body, updatedAt: envelope.updatedAt) }.value
        } catch {
            logger.error("A received \(key.kind.rawValue, privacy: .public) could not be read: \(String(describing: error), privacy: .public)")
            return false
        }
        let decision = decide(for: envelope)
        guard decision == .apply else {
            // Whatever is now to be done instead is done, so that a copy kept here still takes the hub's run.
            return try await carryOut(decision, for: envelope) != nil
        }
        switch item {
        case .conversation(let conversation):
            try await stores.conversations.applyRemote(conversation)
        case .project(let project):
            try await stores.projects.applyRemote(project)
        case .memory(let memory):
            try await stores.memories.applyRemote(memory)
        case .task(let task):
            try await stores.tasks.applyRemote(task)
        }
        let unknown = SyncUnknownFieldsDTO(from: body, known: ReceivedItem.knownFields(of: key.kind))
        stores.sync.updateJournal { journal in
            journal.seen[key] = SyncStamp(date: envelope.updatedAt, writer: envelope.updatedBy)
            journal.tombstones[key] = nil
            journal.unknownFields[key] = unknown.isEmpty ? nil : unknown
        }
        return true
    }
}

/// The part of a task's body that only the hub writes, read on its own so that it is found whatever else the body holds.
private struct TaskRunDTO: Decodable, Sendable {
    let lastRunAt: Double?
    let lastRunFailed: Bool?
}

/// A received item read into the app's models.
private enum ReceivedItem: Sendable {
    case conversation(Conversation)
    case project(Project)
    case memory(Memory)
    case task(ScheduledTask)

    init(kind: SyncItemKind, uuid: UUID, body: JSONValue, updatedAt: Date) throws {
        switch kind {
        case .conversation:
            let dto = try SyncWire.decode(ConversationBodyDTO.self, from: body)
            let taskID = ScheduledTask.ID(referencedBy: body)
            self = .conversation(try Conversation(from: dto, id: Conversation.ID(uuid), modifiedAt: updatedAt, taskID: taskID))
        case .project:
            self = .project(Project(from: try SyncWire.decode(ProjectBodyDTO.self, from: body), id: Project.ID(uuid), updatedAt: updatedAt))
        case .memory:
            // The handle is the store's to give; this one is a stand-in.
            let dto = try SyncWire.decode(MemoryBodyDTO.self, from: body)
            self = .memory(Memory(from: dto, handle: Memory.ID(""), syncID: uuid, updatedAt: updatedAt))
        case .task:
            self = .task(try ScheduledTask(from: try SyncWire.decode(TaskBodyDTO.self, from: body), id: ScheduledTask.ID(uuid), updatedAt: updatedAt))
        }
    }

    static func knownFields(of kind: SyncItemKind) -> Set<String> {
        switch kind {
        case .conversation:
            SyncWire.conversationFields
        case .project:
            SyncWire.projectFields
        case .memory:
            SyncWire.memoryFields
        case .task:
            SyncWire.taskFields
        }
    }
}
