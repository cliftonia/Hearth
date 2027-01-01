import HearthDomain
import SwiftUI

/// The saved prompts: two fields that add one, and the list. Tapping a prompt puts it in the fields to be changed.
/// A prompt is deleted by swiping it, from its menu (touch and hold, or a secondary click on a Mac), or with Edit.
struct PromptsPage: View {
    let presenter: SettingsPresenter

    var body: some View {
        SettingsListPage(
            title: Strings.prompts,
            items: presenter.prompts,
            emptyText: Strings.noPrompts,
            listFooter: Strings.promptsListFooter(number: PromptRules.maximumCount),
            deleteAction: presenter.deletePromptAction,
            header: { editorSection },
            row: { prompt in
                SavedItemRow(
                    name: prompt.name,
                    detail: prompt.text,
                    accessibilityValue: prompt.firstLine,
                    accessibilityHint: Strings.promptEditHint,
                    editAction: { presenter.editPromptAction(prompt.id) }
                )
            }
        )
    }

    /// The name and the text of a new prompt, or of the one being changed, with why it could not be kept beneath.
    private var editorSection: some View {
        @Bindable var viewModel = presenter.viewModel
        let isEditing = viewModel.promptEdit.editingID != nil
        return Section {
            TextField(Strings.promptNamePlaceholder, text: $viewModel.promptNameDraft)
                .accessibilityLabel(Strings.promptName)
            TextField(Strings.promptTextPlaceholder, text: $viewModel.promptTextDraft, axis: .vertical)
                .lineLimit(2...8)
                .accessibilityLabel(Strings.promptText)
            ListEditorButtons(
                saveTitle: isEditing ? Strings.savePromptChanges : Strings.addPrompt,
                canSave: presenter.canSavePrompt,
                isEditing: isEditing,
                saveAction: presenter.savePromptAction,
                cancelAction: presenter.cancelPromptEditAction
            )
        } footer: {
            VStack(alignment: .leading, spacing: HearthSpacing.s8) {
                Text(Strings.promptBlanksHelp)
                Text(Strings.promptsFooter)
                ListEditorError(message: viewModel.promptEdit.error)
            }
        }
    }
}
