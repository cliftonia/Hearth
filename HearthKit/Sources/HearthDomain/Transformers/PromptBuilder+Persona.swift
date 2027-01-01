import Foundation

// The role a chat was given, as the system message tells it.
extension PromptBuilder {
    /// The paragraph of the system message that gives the model the chat's persona: its name, then its instructions.
    ///
    /// The name is quoted and kept to one line, so that it cannot pass itself off as anything else. `nil` for a
    /// persona with no instructions, which no app keeps.
    static func personaPart(for persona: ChatPersona) -> String? {
        let instructions = persona.instructions.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !instructions.isEmpty else {
            return nil
        }
        return "For this conversation, take on this role the user has set up, named \"\(singleLine(persona.name))\":\n\(instructions)"
    }
}
