import Foundation
import HearthCore

// Reading the chats into the index of meanings: one pass over the chats that are new or changed, a chat at a time
// and a few messages to a request, and what ends a pass or passes a chat over.
extension MeaningSearchInteractor {
    /// How the reading of one chat ended.
    enum ReadEndKind: Sendable {
        /// Every message of it is read.
        case whole
        /// The reading was asked to wait.
        case paused
        /// The chat has gone or become private since the reading began.
        case gone
        /// The server answered, and refused: only this chat is passed over.
        case failed
        /// The server could not be reached, or the reading was cancelled: nothing more is asked.
        case stopped
        /// The model now makes vectors of another length than those kept.
        case resized
    }

    /// What was read of one chat.
    struct Reading: Sendable {
        /// The chat as the index is to keep it; `nil` when nothing was made of it.
        var chat: MeaningIndex.Chat?
        var vectorLength = 0
        let end: ReadEndKind
    }

    /// One reading of the chats. Throws only when the vectors turn out to be of another length than those kept.
    func pass(over chats: [Conversation], target: Target, hooks: Hooks) async throws -> PassEndKind {
        let before = currentIndex(for: target)
        // Taken once the index is the model's own, which may itself have begun a new generation.
        let generation = generation
        let isDiscarded = before?.isMadeBy(model: target.model, baseURL: target.baseURL) == false
        // Chats let go of, or a whole index made with another model or server, are reason enough to write the file again.
        if index?.keep(only: Set(chats.map(\.id))) == true || isDiscarded {
            unsavedCount += 1
        }
        savedAt = now()
        let pending = chats
            .filter { index?.chats[$0.id]?.modifiedAt != $0.modifiedAt && tried[$0.id] != $0.modifiedAt }
            .sorted { $0.updatedAt > $1.updatedAt }
        await hooks.onProgress(progress(over: chats))
        var end = PassEndKind.finished
        var failureCount = 0
        for chat in pending {
            let reading = await read(chat, target: target, hooks: hooks)
            guard generation == self.generation else {
                return .stopped
            }
            unsavedCount += try take(reading, of: chat)
            await hooks.onProgress(progress(over: chats))
            if isSaveDue {
                await save(at: generation)
            }
            failureCount = reading.end == .failed ? failureCount + 1 : 0
            if let ended = Self.passEnd(after: reading.end, failureCount: failureCount) {
                end = ended
                break
            }
        }
        if unsavedCount > 0 {
            await save(at: generation)
        }
        return end
    }

    /// How a pass ends after a chat was read so, or `nil` when it goes on with the next chat.
    static func passEnd(after end: ReadEndKind, failureCount: Int) -> PassEndKind? {
        switch end {
        case .whole, .gone, .resized:
            nil
        case .failed:
            failureCount >= failureLimit ? .stopped : nil
        case .paused:
            .paused
        case .stopped:
            .stopped
        }
    }

    /// Takes what was read of a chat into the index, and says how much there is now to write to the file. A chat
    /// that has gone is let go of; one the server refused is remembered, so that it is not asked about again
    /// until it changes.
    private func take(_ reading: Reading, of chat: Conversation) throws -> Int {
        switch reading.end {
        case .resized:
            throw LengthChanged()
        case .gone:
            return index?.remove(chat.id) == true ? 1 : 0
        case .failed:
            tried[chat.id] = chat.modifiedAt
        case .whole, .paused, .stopped:
            break
        }
        guard let read = reading.chat else {
            return 0
        }
        guard index?.set(read, for: chat.id, vectorLength: reading.vectorLength) == true else {
            throw LengthChanged()
        }
        return max(read.messageIDs.count, 1)
    }

    /// One chat as the index keeps it: the vectors kept for the messages whose words are unchanged, and new ones
    /// from the server for the rest, a few at a time. A message the server makes nothing usable of is left out.
    ///
    /// A reading broken off, by a wait or a failure, keeps the vectors made by then under a stamp that is not the
    /// chat's (`MeaningIndex.unfinishedStamp`), so that only the rest is asked for the next time. Of a chat that
    /// has gone or become private nothing is kept, whether it went before a request or while the server answered
    /// one: it is asked about once more after the last answer, which for a short chat is its only one.
    private func read(_ chat: Conversation, target: Target, hooks: Hooks) async -> Reading {
        // Asked before the chat's words are gone through, which for a long chat is work in itself.
        if let end = await interruption(of: chat.id, hooks: hooks) {
            return Reading(end: end)
        }
        let prefix = EmbeddingModelRule.prefixes(for: target.model).document
        let texts = chat.messages.compactMap { message in
            MeaningIndex.text(of: message).map { (id: message.id, text: $0, fingerprint: MeaningIndex.fingerprint($0)) }
        }
        var vectors = texts.map { index?.vector(for: $0.id, fingerprint: $0.fingerprint, in: chat.id) }
        let missing = vectors.indices.filter { vectors[$0] == nil }
        var end = ReadEndKind.whole
        for start in stride(from: 0, to: missing.count, by: Self.batchSize) {
            if start > 0, let interruption = await interruption(of: chat.id, hooks: hooks) {
                end = interruption
                break
            }
            let places = missing[start..<min(start + Self.batchSize, missing.count)]
            do {
                let made = try await provider.embed(target.baseURL, target.model, places.map { prefix + texts[$0].text })
                for (place, vector) in zip(places, made) {
                    vectors[place] = MeaningIndex.stored(vector)
                }
            } catch {
                // Only what kind of failure it was is logged, never what was being read.
                logger.info("A chat was not read for search by meaning: \(String(describing: type(of: error)), privacy: .public)")
                end = Self.isOutage(error) ? .stopped : .failed
                break
            }
        }
        if !missing.isEmpty, end != .gone, await !hooks.isWanted(chat.id) {
            end = .gone
        }
        let kept = texts.indices.filter { vectors[$0] != nil }
        // Gone, or broken off before any vector was made: there is nothing new to keep.
        let hasNew = kept.count > texts.count - missing.count
        guard end == .whole || (end != .gone && hasNew) else {
            return Reading(end: end)
        }
        let stored = kept.compactMap { vectors[$0] }
        let vectorLength = stored.first?.count ?? 0
        guard stored.allSatisfy({ $0.count == vectorLength }) else {
            return Reading(end: .resized)
        }
        let read = MeaningIndex.Chat(
            modifiedAt: end == .whole ? chat.modifiedAt : MeaningIndex.unfinishedStamp,
            messageIDs: kept.map { texts[$0].id },
            fingerprints: kept.map { texts[$0].fingerprint },
            vectors: stored.flatMap { $0 }
        )
        return Reading(chat: read, vectorLength: vectorLength, end: end)
    }

    /// Why a chat is not to be read further, if there is a reason: the reading was cancelled, the chat has gone or
    /// become private, or the reading is to wait.
    private func interruption(of id: Conversation.ID, hooks: Hooks) async -> ReadEndKind? {
        if Task.isCancelled {
            return .stopped
        }
        guard await hooks.isWanted(id) else {
            return .gone
        }
        return await hooks.isPaused() ? .paused : nil
    }

    /// Whether a failure says the server cannot be reached at all, or that the reading was cancelled, and not that
    /// the server refused what it was sent.
    private static func isOutage(_ error: any Error) -> Bool {
        error is CancellationError || error is URLError
    }

    /// How much of the chats has been read. A chat not yet read is counted by the messages likely to be read.
    private func progress(over chats: [Conversation]) -> MeaningIndexProgress {
        var read = 0
        var total = 0
        for chat in chats {
            if let kept = index?.chats[chat.id], kept.modifiedAt == chat.modifiedAt {
                read += kept.messageIDs.count
                total += kept.messageIDs.count
            } else {
                total += chat.messages.lazy.filter(MeaningIndex.isLikelyRead).count
            }
        }
        return MeaningIndexProgress(read: read, total: total)
    }
}
