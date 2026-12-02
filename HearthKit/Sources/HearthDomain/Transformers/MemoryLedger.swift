import Foundation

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

    /// One line, trimmed and cut to length.
    private func normalised(_ text: String) -> String {
        String(text.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(Self.maximumLength))
    }

    /// Why a fact cannot be kept, if it cannot: it is empty, or already remembered, whatever its case or accents.
    private func refusal(for fact: String, among memories: [Memory]) -> MemoryRefusalKind? {
        if fact.isEmpty {
            return .empty
        }
        return memories.contains { isSameFact($0.text, fact) } ? .alreadySaved : nil
    }

    /// Whether two memories say the same thing, whatever their case or accents.
    func isSameFact(_ first: String, _ second: String) -> Bool {
        first.compare(second, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
    }

    /// Handles count upwards and are never reused, so a stale handle cannot point at a newer memory.
    func nextID(after memories: [Memory]) -> Memory.ID {
        let highest = memories.compactMap { Int($0.id.rawValue.dropFirst()) }.max() ?? 0
        return Memory.ID("m\(highest + 1)")
    }
}
