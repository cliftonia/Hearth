import Foundation
import HearthCore

/// A message the user writes often, kept under a short name so that it can be called up in the composer by typing
/// a slash. Kept on this device only; it is never synced.
public struct SavedPrompt: Identifiable, Hashable, Codable, Sendable {
    public typealias ID = Tagged<SavedPrompt, UUID>

    public let id: ID
    /// What the prompt is found by: one short line, unlike every other prompt's whatever its case.
    public let name: String
    /// What is put in the composer when the prompt is chosen.
    public let text: String
    /// When the prompt was added or last changed; the list is ordered by it.
    public let updatedAt: Date

    public init(id: ID = ID(UUID()), name: String, text: String, updatedAt: Date = Date()) {
        self.id = id
        self.name = name
        self.text = text
        self.updatedAt = updatedAt
    }

    /// The first line of the text, for a row that has room for one.
    public var firstLine: String {
        text.firstLine
    }
}

/// Why a saved prompt was not kept.
public enum PromptRefusalKind: Error, Sendable, Equatable {
    /// The name is empty.
    case emptyName
    /// The name is longer than `PromptRules.maximumNameLength`.
    case nameTooLong
    /// There is no text to put in the composer.
    case emptyText
    /// The text is longer than `PromptRules.maximumTextLength`.
    case textTooLong
    /// Another prompt already has the name, whatever its case.
    case duplicateName
    /// There is no room for another prompt.
    case full
    /// The change could not be written to disk.
    case notStored
}
