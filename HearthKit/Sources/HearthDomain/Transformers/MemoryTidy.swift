import Foundation
import HearthCore

/// What tidying the list of memories would change, for the user to approve before anything does.
///
/// A plan is known by what it would change, which is how the sheet that shows one tells it from another.
public struct MemoryTidyPlan: Sendable, Hashable, Identifiable {
    /// The memories that would go: merged into another, or dropped because a later one contradicts them.
    public let removed: [Memory]
    /// The notes that would be added, each new or a rewording of what goes, in the order proposed.
    public let added: [String]
    /// How many memories stay exactly as they are.
    public let unchangedCount: Int

    public var id: MemoryTidyPlan { self }

    public init(removed: [Memory], added: [String], unchangedCount: Int) {
        self.removed = removed
        self.added = added
        self.unchangedCount = unchangedCount
    }
}

/// Reads a tidier list of memories out of a model's answer, and works out what it would change.
public struct MemoryTidy: Sendable {
    /// The fewest memories worth tidying.
    public static let minimumCount = 8

    private let ledger = MemoryLedger()

    public init() {}

    /// The notes in the answer: the lines that begin with a bullet, as the request asks ("- note"), without the
    /// bullet or wrapping quotes, and any line that is one of the present memories word for word, which is kept
    /// exactly so. Every other line is left out, so an answer in prose (a refusal, an introduction, a heading, a
    /// code fence) holds no notes at all and is refused as an empty list is. So is a note that ends in a colon or
    /// repeats an earlier one, whatever its case.
    ///
    /// `nil` when any note is longer than a memory may be: the list is then not what was asked for, and cutting or
    /// dropping the note would lose what it said.
    public func notes(from answer: String, current: [Memory]) -> [String]? {
        let kept = Set(current.map(\.text))
        var notes: [String] = []
        for line in answer.split(whereSeparator: \.isNewline) {
            let whole = line.collapsingWhitespace
            let listed = MemoryNoteLine.bulleted(whole)
            guard let note = [whole, listed].compactMap({ $0 }).first(where: kept.contains) ?? listed.map(MemoryNoteLine.unwrapped) else {
                continue
            }
            guard note.count <= MemoryLedger.maximumLength else {
                return nil
            }
            guard !note.isEmpty, !note.hasSuffix(":"), !notes.contains(where: { ledger.isSameFact($0, note) }) else {
                continue
            }
            notes.append(note)
        }
        return notes
    }

    /// What replacing the present memories with the proposed notes would change.
    ///
    /// `nil` when the proposal is refused: it is empty, it has more notes than there are now, or it is the present
    /// list in whatever order.
    public func plan(for proposed: [String], current: [Memory]) -> MemoryTidyPlan? {
        guard !proposed.isEmpty, proposed.count <= current.count else {
            return nil
        }
        let proposedTexts = Set(proposed)
        let currentTexts = Set(current.map(\.text))
        let removed = current.filter { !proposedTexts.contains($0.text) }
        let added = proposed.filter { !currentTexts.contains($0) }
        guard !removed.isEmpty || !added.isEmpty else {
            return nil
        }
        return MemoryTidyPlan(removed: removed, added: added, unchangedCount: current.count - removed.count)
    }
}
