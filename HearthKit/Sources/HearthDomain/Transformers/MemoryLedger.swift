import Foundation
import HearthCore

/// The rules for what may be remembered: short, few, and never the same thing twice.
public struct MemoryLedger: Sendable {
    /// The most memories kept at once.
    public static let maximumCount = 50
    /// The most characters one memory may hold.
    public static let maximumLength = 200

    public init() {}

    /// Applies one change and returns the memories as they then stand, with what became of the request.
    public func applying(_ request: MemoryRequest, to memories: [Memory], isFromUser: Bool, now: Date) -> (memories: [Memory], outcome: MemoryOutcome) {
        switch request {
        case .save(let text):
            let fact = normalised(text)
            if let refusal = refusal(for: fact, among: memories) {
                return (memories, .refused(refusal))
            }
            guard memories.count < Self.maximumCount else {
                return (memories, .refused(.full))
            }
            let memory = Memory(id: nextID(after: memories), text: fact, isFromUser: isFromUser, createdAt: now, updatedAt: now)
            return (memories + [memory], .saved(memory))
        case .update(let id, let text):
            guard let existing = memories.first(where: { $0.id == id }) else {
                return (memories, .refused(.notFound))
            }
            guard isFromUser || !existing.isFromUser else {
                return (memories, .refused(.writtenByUser))
            }
            let fact = normalised(text)
            if let refusal = refusal(for: fact, among: memories.filter { $0.id != id }) {
                return (memories, .refused(refusal))
            }
            let memory = Memory(id: id, text: fact, isFromUser: isFromUser, createdAt: existing.createdAt, updatedAt: now, syncID: existing.syncID)
            return (memories.map { $0.id == id ? memory : $0 }, .updated(memory))
        case .delete(let id):
            guard let existing = memories.first(where: { $0.id == id }) else {
                return (memories, .refused(.notFound))
            }
            guard isFromUser || !existing.isFromUser else {
                return (memories, .refused(.writtenByUser))
            }
            return (memories.filter { $0.id != id }, .deleted(existing))
        }
    }

    /// The memories as they stand once a tidying the user approved is made in one change: the ones marked are
    /// forgotten and the notes added as the user's own, since they read and approved them as they do the ones
    /// they write by hand. `nil` when the change cannot be made, in which case none of it is.
    ///
    /// A memory that has changed or gone since it was marked is left alone. A note that only rewords a marked
    /// memory, in its case or accents, takes that memory's place, as the list will not hold the same thing twice;
    /// one that says what an unmarked memory already says is as good as added. An empty note cannot be kept.
    /// The list may not end longer than its limit, nor, where other devices have filled it past that, longer than
    /// it began.
    public func replacing(_ removed: [Memory], with notes: [String], in memories: [Memory], now: Date) -> [Memory]? {
        var marked = removed.filter(memories.contains)
        var after = memories
        for note in notes {
            let fact = normalised(note)
            guard !fact.isEmpty else {
                return nil
            }
            if let index = marked.firstIndex(where: { isSameFact($0.text, fact) }) {
                let old = marked.remove(at: index)
                guard !after.contains(where: { $0.id != old.id && isSameFact($0.text, fact) }) else {
                    continue
                }
                let reworded = Memory(id: old.id, text: fact, isFromUser: true, createdAt: old.createdAt, updatedAt: now, syncID: old.syncID)
                after = after.map { $0.id == old.id ? reworded : $0 }
            } else if !after.contains(where: { isSameFact($0.text, fact) }) {
                after.append(Memory(id: nextID(after: after), text: fact, isFromUser: true, createdAt: now, updatedAt: now))
            }
        }
        after.removeAll(where: marked.contains)
        return after.count <= max(memories.count, Self.maximumCount) ? after : nil
    }

    /// One line, trimmed and cut to length.
    private func normalised(_ text: String) -> String {
        String(text.collapsingWhitespace.prefix(Self.maximumLength))
    }

    /// Why a fact cannot be kept, if it cannot: it is empty, or already remembered, whatever its case or accents.
    private func refusal(for fact: String, among memories: [Memory]) -> MemoryRefusalKind? {
        if fact.isEmpty {
            return .empty
        }
        return memories.contains { isSameFact($0.text, fact) } ? .alreadySaved : nil
    }

    /// Whether two memories say the same thing, whatever their case or accents.
    public func isSameFact(_ first: String, _ second: String) -> Bool {
        first.compare(second, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
    }

    /// Handles count upwards and are never reused, so a stale handle cannot point at a newer memory.
    func nextID(after memories: [Memory]) -> Memory.ID {
        let highest = memories.compactMap { Int($0.id.rawValue.dropFirst()) }.max() ?? 0
        return Memory.ID("m\(highest + 1)")
    }
}
