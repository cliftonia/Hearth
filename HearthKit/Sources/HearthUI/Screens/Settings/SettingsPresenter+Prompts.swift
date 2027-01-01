import Foundation
import HearthDomain
import os

// The saved prompts page: the list, and the two fields that add a prompt or change the one tapped.
extension SettingsPresenter {
    var prompts: [SavedPrompt] { dependencies.promptStore.prompts }

    /// "3 saved", or "None".
    var promptsStatus: String {
        prompts.isEmpty ? Strings.promptsNone : Strings.promptsSaved(number: prompts.count)
    }

    /// Whether both fields hold something, so that there is a prompt to keep.
    var canSavePrompt: Bool {
        Self.isFilled(viewModel.promptNameDraft, viewModel.promptTextDraft)
    }

    /// Keeps what the two fields hold, as a new prompt or as the one being changed, and empties them. A prompt that
    /// cannot be kept stays in the fields, with the reason beneath them.
    func savePromptAction() async {
        await saveEntry(in: \.promptEdit, message: Self.message, clear: clearPromptDraft) { id throws(PromptRefusalKind) in
            try await dependencies.promptStore.save(name: viewModel.promptNameDraft, text: viewModel.promptTextDraft, as: id)
        }
    }

    /// Puts a saved prompt in the two fields, to be changed.
    func editPromptAction(_ id: SavedPrompt.ID) {
        guard let prompt = prompts.first(where: { $0.id == id }) else {
            return
        }
        viewModel.promptEdit = ListEditState(editingID: id)
        viewModel.promptNameDraft = prompt.name
        viewModel.promptTextDraft = prompt.text
    }

    /// Empties the two fields, leaving a prompt that was being changed as it was.
    func cancelPromptEditAction() {
        endEdit(in: \.promptEdit, clear: clearPromptDraft)
    }

    /// Deletes a saved prompt. If it was the one being changed, the fields are emptied.
    func deletePromptAction(_ id: SavedPrompt.ID) async {
        await deleteEntry(id, in: \.promptEdit, failure: Strings.promptNotDeleted, clear: clearPromptDraft) {
            try await dependencies.promptStore.delete(id)
        }
    }

    private func clearPromptDraft() {
        viewModel.promptNameDraft = ""
        viewModel.promptTextDraft = ""
    }

    /// Why a prompt was not kept, said to the user.
    private static func message(for refusal: PromptRefusalKind) -> String {
        switch refusal {
        case .emptyName:
            Strings.promptNameMissing
        case .nameTooLong:
            Strings.promptNameTooLong(number: PromptRules.maximumNameLength)
        case .emptyText:
            Strings.promptTextMissing
        case .textTooLong:
            Strings.promptTextTooLong(number: PromptRules.maximumTextLength)
        case .duplicateName:
            Strings.promptNameTaken
        case .full:
            Strings.promptsFull(number: PromptRules.maximumCount)
        case .notStored:
            Strings.promptNotSaved
        }
    }
}
