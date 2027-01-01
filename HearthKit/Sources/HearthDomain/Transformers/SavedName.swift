import Foundation
import HearthCore

/// What the names of saved prompts and personas have in common: each is one short line, and no two in a list are
/// alike whatever their case.
enum SavedName {
    /// The most characters a name may hold.
    static let maximumLength = 40

    /// The name on one line, trimmed: a line break within it becomes a space.
    static func normalised(_ name: String) -> String {
        name.singleLine.trimmingCharacters(in: .whitespaces)
    }

    /// Whether one of the names already held is the given one, whatever its case.
    static func isTaken(_ name: String, among names: [String]) -> Bool {
        names.contains { $0.compare(name, options: .caseInsensitive) == .orderedSame }
    }
}
