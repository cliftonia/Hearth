import Foundation
import Observation

/// The personas, newest first, shared by the chat and the settings. They stay on this device.
@MainActor
@Observable
public final class PersonaStore {
    public private(set) var personas: [Persona] = []

    private let provider: PersonaDataProvider
    private let rules: PersonaRules
    private let clock: @MainActor () -> Date
    @ObservationIgnored private let writer: ListWriter<Persona>

    /// - Parameters:
    ///   - rules: What may be kept, and how a new one is named.
    ///   - clock: The time changes are stamped with.
    public init(provider: PersonaDataProvider, rules: PersonaRules = PersonaRules(), clock: @escaping @MainActor () -> Date = { Date() }) {
        self.provider = provider
        self.rules = rules
        self.clock = clock
        writer = ListWriter(save: provider.save)
    }

    /// Reads the personas from disk, newest first.
    public func load() async throws {
        personas = try await provider.load().sorted { $0.updatedAt > $1.updatedAt }
    }

    /// Adds a persona, or changes the one with the given identifier, puts it at the top of the list and writes the
    /// list to disk. One the rules turn down changes nothing; one that cannot be written is undone and refused as
    /// not stored. A chat that already uses the persona keeps the copy it took.
    @discardableResult
    public func save(_ draft: PersonaDraft, as id: Persona.ID? = nil) async throws(PersonaRefusalKind) -> Persona {
        let after = try rules.saving(draft, as: id, in: personas, now: clock()).get()
        do {
            try await keep(after)
        } catch {
            throw .notStored
        }
        // The rules put the persona they keep first.
        return after[0]
    }

    /// Removes a persona from the list and from disk. One not held is no change. If that cannot be written the
    /// persona is put back and the error is thrown.
    public func delete(_ id: Persona.ID) async throws {
        guard personas.contains(where: { $0.id == id }) else {
            return
        }
        try await keep(personas.filter { $0.id != id })
    }

    /// Removes every persona, as when the user erases everything on the device.
    /// If that cannot be written the personas are put back and the error is thrown.
    public func eraseAll() async throws {
        try await keep([])
    }

    /// Takes the list as it now is and writes it, undoing the change if it cannot be written.
    private func keep(_ after: [Persona]) async throws {
        try await writer.keep(after, replacing: personas) { personas = $0 }
    }
}
