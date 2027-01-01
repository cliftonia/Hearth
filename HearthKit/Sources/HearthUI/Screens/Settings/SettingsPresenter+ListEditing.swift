import Foundation
import os

// What the list pages of the settings share: the saved prompts and the personas each have fields that add an entry
// or change the one tapped, and this is how those fields are kept, emptied and answered.
extension SettingsPresenter {
    /// Where a list page keeps how its fields stand.
    typealias EditState<ID: Hashable> = ReferenceWritableKeyPath<SettingsViewModel, ListEditState<ID>>

    /// Whether every one of the fields holds something other than blank space.
    static func isFilled(_ fields: String...) -> Bool {
        fields.allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    /// Keeps what a page's fields hold, as a new entry or as the one being changed, and empties them. An entry
    /// that cannot be kept stays in the fields, with the reason beneath them.
    ///
    /// - Parameters:
    ///   - message: Why an entry was not kept, said to the user.
    ///   - clear: Empties the page's own fields.
    ///   - save: Keeps the entry, as the one with the given identifier if there is one.
    func saveEntry<ID, Refusal: Error>(
        in state: EditState<ID>,
        message: (Refusal) -> String,
        clear: () -> Void,
        save: (ID?) async throws(Refusal) -> Void
    ) async {
        do {
            try await save(viewModel[keyPath: state].editingID)
            endEdit(in: state, clear: clear)
        } catch {
            viewModel[keyPath: state].error = message(error)
        }
    }

    /// Empties a page's fields, leaving an entry that was being changed as it was.
    func endEdit<ID>(in state: EditState<ID>, clear: () -> Void) {
        viewModel[keyPath: state] = ListEditState()
        clear()
    }

    /// Deletes an entry. If it was the one being changed, the fields are emptied. A failure is logged, and said
    /// beneath the fields.
    func deleteEntry<ID>(_ id: ID, in state: EditState<ID>, failure: String, clear: () -> Void, delete: () async throws -> Void) async {
        do {
            try await delete()
            if viewModel[keyPath: state].editingID == id {
                endEdit(in: state, clear: clear)
            }
        } catch {
            logger.error("Deleting an entry of a settings list failed: \(error.localizedDescription, privacy: .public)")
            viewModel[keyPath: state].error = failure
        }
    }
}
