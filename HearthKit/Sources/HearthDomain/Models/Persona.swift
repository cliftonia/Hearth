import Foundation
import HearthCore

/// A set-up the user saves to give a chat in one tap: a role for the model to take on, and, if they like, the model
/// and the effort that suit it. Kept on this device only; it is never synced as a list. A chat that uses one keeps
/// its own copy of the role (`ChatPersona`).
public struct Persona: Identifiable, Hashable, Codable, Sendable {
    public typealias ID = Tagged<Persona, UUID>

    public let id: ID
    /// What the persona is chosen by: one short line, unlike every other persona's whatever its case.
    public let name: String
    /// The role, as the model is told it in every chat that uses the persona.
    public let instructions: String
    /// The model a chat is switched to when the persona is chosen; `nil` for no preference. Kept by its identifier,
    /// so that a model the server no longer offers simply counts as no preference.
    public let modelID: ChatModel.ID?
    /// How hard the model is to think in a chat that uses the persona; `nil` for no preference.
    public let thinkingLevel: ThinkingLevelKind?
    /// When the persona was added or last changed; the list is ordered by it.
    public let updatedAt: Date

    public init(
        id: ID = ID(UUID()),
        name: String,
        instructions: String,
        modelID: ChatModel.ID? = nil,
        thinkingLevel: ThinkingLevelKind? = nil,
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.instructions = instructions
        self.modelID = modelID
        self.thinkingLevel = thinkingLevel
        self.updatedAt = updatedAt
    }

    /// The role as a chat keeps it.
    public var snapshot: ChatPersona {
        ChatPersona(name: name, instructions: instructions)
    }

    /// The first line of the instructions, for a row that has room for one.
    public var firstLine: String {
        instructions.firstLine
    }
}

/// The role a chat was given when a persona was chosen for it: a copy of the persona's name and instructions as
/// they then stood. The chat keeps it, and syncs it, so that it goes on behaving the same on another device and
/// after the persona is changed or deleted.
public struct ChatPersona: Hashable, Codable, Sendable {
    public let name: String
    public let instructions: String

    public init(name: String, instructions: String) {
        self.name = name
        self.instructions = instructions
    }
}

/// What the user wrote for a persona, before the rules have looked at it.
public struct PersonaDraft: Hashable, Sendable {
    public let name: String
    public let instructions: String
    public let modelID: ChatModel.ID?
    public let thinkingLevel: ThinkingLevelKind?

    public init(name: String, instructions: String, modelID: ChatModel.ID? = nil, thinkingLevel: ThinkingLevelKind? = nil) {
        self.name = name
        self.instructions = instructions
        self.modelID = modelID
        self.thinkingLevel = thinkingLevel
    }
}

/// Why a persona was not kept.
public enum PersonaRefusalKind: Error, Sendable, Equatable {
    /// The name is empty.
    case emptyName
    /// The name is longer than `PersonaRules.maximumNameLength`.
    case nameTooLong
    /// There are no instructions to give the model.
    case emptyInstructions
    /// The instructions are longer than `PersonaRules.maximumInstructionsLength`.
    case instructionsTooLong
    /// Another persona already has the name, whatever its case.
    case duplicateName
    /// There is no room for another persona.
    case full
    /// The change could not be written to disk.
    case notStored
}
