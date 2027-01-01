import Foundation
import HearthCore

/// One line of a model's answer, read as a note about the user.
enum MemoryNoteLine {
    /// The pairs of marks a model may wrap a line in.
    private static let wrappers: [(open: String, close: String)] = [
        ("\"", "\""), ("“", "”"), ("‘", "’"), ("'", "'"), ("**", "**"), ("*", "*"), ("_", "_")
    ]

    /// The line on one run of single spaces, without a list marker (-, *, •, 1. or 1)) before it.
    static func unmarked(_ line: some StringProtocol) -> String {
        line.collapsingWhitespace
            .replacingOccurrences(of: #"^([-*•]|\d+[.)])\s+"#, with: "", options: .regularExpression)
    }

    /// What follows the bullet (-, * or •) a line of a list begins with; `nil` for a line that begins with none,
    /// which is how prose, a heading or a code fence is told from a note that was asked for as "- note".
    static func bulleted(_ line: String) -> String? {
        guard let marker = line.range(of: #"^[-*•]\s+"#, options: .regularExpression) else {
            return nil
        }
        return String(line[marker.upperBound...])
    }

    /// The line without the quotes, asterisks or underscores wrapped around the whole of it.
    static func unwrapped(_ line: String) -> String {
        var line = line
        while let wrapper = wrappers.first(where: { line.count > $0.open.count + $0.close.count && line.hasPrefix($0.open) && line.hasSuffix($0.close) }) {
            line = String(line.dropFirst(wrapper.open.count).dropLast(wrapper.close.count)).trimmingCharacters(in: .whitespaces)
        }
        return line
    }
}

/// Reads out of a model's answer the ways of working it learned from one conversation.
public struct MemoryLessons: Sendable {
    /// How many notes are asked for, and the most that are kept.
    public static let maximumCount = 3
    /// What every note begins with.
    static let opening = "How to "

    private let ledger = MemoryLedger()

    public init() {}

    /// The notes in the answer: lines beginning "How to", without list markers or wrapping quotes, each within a
    /// memory's length. One that says what another does, or what is already remembered, is left out, whatever its
    /// case; so is every other line, the word NONE among them. Never more than three.
    public func notes(from answer: String, existing: [Memory]) -> [String] {
        var notes: [String] = []
        for line in answer.split(whereSeparator: \.isNewline) {
            let note = MemoryNoteLine.unwrapped(MemoryNoteLine.unmarked(line))
            guard note.count > Self.opening.count, note.count <= MemoryLedger.maximumLength,
                  note.prefix(Self.opening.count).lowercased() == Self.opening.lowercased(),
                  !(existing.map(\.text) + notes).contains(where: { ledger.isSameFact($0, note) }) else {
                continue
            }
            notes.append(note)
        }
        return Array(notes.prefix(Self.maximumCount))
    }
}
