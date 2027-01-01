import Foundation
import HearthData

// After an update of the app: reading into the chats what an older build kept for them without knowing it.
extension SyncInteractor {
    /// Reads into each chat the fields an older build of the app kept for it without knowing them, and this build
    /// knows: its other versions, or a message's model, figures or summary.
    ///
    /// An older build carries such fields only in the journal. Updated, the app would never read them, as a chat
    /// whose stamp has not changed is not pulled again, and its first change to the chat would write the field
    /// afresh over what other devices put there. So the chat is written as it would be sent, the kept fields are
    /// put back into it, and the whole is read as a chat received; what is still unknown stays kept. A private
    /// chat has none, and a chat being written to waits for the next run.
    ///
    /// Tags are the one kept field the chat may by now have of its own, given here since the update: then the
    /// chat carries both, its own first and then the kept ones it lacks, up to the most a chat may carry, where
    /// every other field it writes stands as written. Joining them is a change made here, stamped and sent, so
    /// that the hub and the other devices come to hold the same tags.
    @MainActor
    func adoptKnownFields() async {
        var adopted: Set<SyncItemKey> = []
        for (key, kept) in stores.sync.journal.unknownFields where key.kind == .conversation {
            guard kept.holdsKnownFields(known: SyncWire.conversationFields), let uuid = key.uuid,
                  let conversation = stores.conversations.conversation(for: Conversation.ID(uuid)), !conversation.isPrivate,
                  !isBusy(conversation.id) else {
                continue
            }
            do {
                if try await adopt(kept, into: conversation, key: key) {
                    adopted.insert(key)
                }
            } catch {
                logger.error("Fields kept for a chat could not be read into it: \(String(describing: error), privacy: .public)")
            }
        }
        if !adopted.isEmpty {
            logger.info("Read kept fields into \(adopted.count, privacy: .public) chats")
            didApplyRemote(adopted)
        }
    }

    /// Reads the kept fields into one chat and writes it, leaving kept what is still unknown.
    ///
    /// - Returns: Whether the chat was written. It is not when it changed while its body was being built, since
    ///   what was built is then an older copy that would undo the change; the next run reads the fields into it.
    @MainActor
    private func adopt(_ kept: SyncUnknownFieldsDTO, into conversation: Conversation, key: SyncItemKey) async throws -> Bool {
        let body = try await Task.detached { kept.merged(into: try conversation.syncBody()) }.value
        guard stores.conversations.conversation(for: conversation.id)?.modifiedAt == conversation.modifiedAt else {
            return false
        }
        let dto = try SyncWire.decode(ConversationBodyDTO.self, from: body)
        let taskID = ScheduledTask.ID(referencedBy: body)
        try await stores.conversations.applyRemote(
            Conversation(from: dto, id: conversation.id, modifiedAt: conversation.modifiedAt, taskID: taskID)
        )
        let keptTags = kept.body["tags"]?.arrayValue?.compactMap(\.stringValue) ?? []
        if !conversation.tags.isEmpty, !keptTags.isEmpty {
            try await stores.conversations.addTags(keptTags.joined(separator: ","), to: conversation.id)
        }
        let left = SyncUnknownFieldsDTO(from: body, known: SyncWire.conversationFields)
        stores.sync.updateJournal { $0.unknownFields[key] = left.isEmpty ? nil : left }
        return true
    }
}
