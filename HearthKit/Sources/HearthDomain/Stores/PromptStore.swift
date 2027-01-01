import Foundation
import Observation

/// The saved prompts, newest first, shared by the composer and the settings. They stay on this device.
@MainActor
@Observable
public final class PromptStore {
    public private(set) var prompts: [SavedPrompt] = []

    private let provider: PromptDataProvider
    private let rules: PromptRules
    private let clock: @MainActor () -> Date
    @ObservationIgnored private let writer: ListWriter<SavedPrompt>

    /// - Parameters:
    ///   - rules: What may be kept, and how a new one is named.
    ///   - clock: The time changes are stamped with.
    public init(provider: PromptDataProvider, rules: PromptRules = PromptRules(), clock: @escaping @MainActor () -> Date = { Date() }) {
        self.provider = provider
        self.rules = rules
        self.clock = clock
        writer = ListWriter(save: provider.save)
    }

    /// Reads the prompts from disk, newest first.
    public func load() async throws {
        prompts = try await provider.load().sorted { $0.updatedAt > $1.updatedAt }
    }

    /// Adds a prompt, or changes the one with the given identifier, puts it at the top of the list and writes the
    /// list to disk. One the rules turn down changes nothing; one that cannot be written is undone and refused as
    /// not stored.
    @discardableResult
    public func save(name: String, text: String, as id: SavedPrompt.ID? = nil) async throws(PromptRefusalKind) -> SavedPrompt {
        let after = try rules.saving(name: name, text: text, as: id, in: prompts, now: clock()).get()
        do {
            try await keep(after)
        } catch {
            throw .notStored
        }
        // The rules put the prompt they keep first.
        return after[0]
    }

    /// Removes a prompt from the list and from disk. One not held is no change. If that cannot be written the
    /// prompt is put back and the error is thrown.
    public func delete(_ id: SavedPrompt.ID) async throws {
        guard prompts.contains(where: { $0.id == id }) else {
            return
        }
        try await keep(prompts.filter { $0.id != id })
    }

    /// Removes every prompt, as when the user erases everything on the device.
    /// If that cannot be written the prompts are put back and the error is thrown.
    public func eraseAll() async throws {
        try await keep([])
    }

    /// Takes the list as it now is and writes it, undoing the change if it cannot be written.
    private func keep(_ after: [SavedPrompt]) async throws {
        try await writer.keep(after, replacing: prompts) { prompts = $0 }
    }
}
