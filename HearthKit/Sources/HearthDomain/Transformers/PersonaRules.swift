import Foundation

/// The rules for what may be kept as a persona: a short name on one line that no other persona has, some
/// instructions, and not too many of them.
public struct PersonaRules: Sendable {
    /// The most personas kept at once.
    public static let maximumCount = 50
    /// The most characters a persona's name may hold.
    public static let maximumNameLength = SavedName.maximumLength
    /// The most characters a persona's instructions may hold.
    public static let maximumInstructionsLength = 4_000

    /// Names a new persona.
    private let makeID: @Sendable () -> UUID

    public init(makeID: @escaping @Sendable () -> UUID = { UUID() }) {
        self.makeID = makeID
    }

    /// The personas as they stand once one is added or changed, newest first, or why it cannot be kept.
    ///
    /// - Parameter id: The persona being changed. `nil`, or one no longer in the list, adds a new persona.
    public func saving(_ draft: PersonaDraft, as id: Persona.ID?, in personas: [Persona], now: Date) -> Result<[Persona], PersonaRefusalKind> {
        let name = SavedName.normalised(draft.name)
        let instructions = draft.instructions.trimmingCharacters(in: .whitespacesAndNewlines)
        let others = personas.filter { $0.id != id }
        if let refusal = refusal(name: name, instructions: instructions, among: others) {
            return .failure(refusal)
        }
        // Only a new persona needs room: one being changed already has its place, and keeps its identifier.
        let isChange = others.count < personas.count
        guard isChange || personas.count < Self.maximumCount else {
            return .failure(.full)
        }
        let kept = Persona(
            id: (isChange ? id : nil) ?? Persona.ID(makeID()),
            name: name,
            instructions: instructions,
            modelID: draft.modelID,
            thinkingLevel: draft.thinkingLevel,
            updatedAt: now
        )
        return .success([kept] + others)
    }

    /// Why a name and instructions cannot be kept beside the other personas, if they cannot.
    private func refusal(name: String, instructions: String, among others: [Persona]) -> PersonaRefusalKind? {
        if name.isEmpty {
            return .emptyName
        }
        if name.count > Self.maximumNameLength {
            return .nameTooLong
        }
        if instructions.isEmpty {
            return .emptyInstructions
        }
        if instructions.count > Self.maximumInstructionsLength {
            return .instructionsTooLong
        }
        return SavedName.isTaken(name, among: others.map(\.name)) ? .duplicateName : nil
    }
}
