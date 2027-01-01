import HearthDomain
import SwiftUI

/// The personas: the fields that add one, and the list. Tapping a persona puts it in the fields to be changed.
/// A persona is deleted by swiping it, from its menu (touch and hold, or a secondary click on a Mac), or with Edit.
struct PersonasPage: View {
    let presenter: SettingsPresenter

    var body: some View {
        SettingsListPage(
            title: Strings.personas,
            items: presenter.personas,
            emptyText: Strings.noPersonas,
            listFooter: Strings.personasListFooter(number: PersonaRules.maximumCount),
            deleteAction: presenter.deletePersonaAction,
            header: { editorSection },
            row: personaRow
        )
    }

    /// The name, the instructions and what is preferred of a new persona, or of the one being changed, with why it
    /// could not be kept beneath.
    private var editorSection: some View {
        @Bindable var viewModel = presenter.viewModel
        let isEditing = viewModel.personaEdit.editingID != nil
        return Section {
            TextField(Strings.personaNamePlaceholder, text: $viewModel.personaNameDraft)
                .accessibilityLabel(Strings.personaName)
            TextField(Strings.personaInstructionsPlaceholder, text: $viewModel.personaInstructionsDraft, axis: .vertical)
                .lineLimit(3...10)
                .accessibilityLabel(Strings.personaInstructions)
            // Each picker's title is its label, and what is chosen its value: VoiceOver reads "Model, No preference".
            // A label set on the picker as well is given to both, and the choice is then never read.
            Picker(Strings.personaModel, selection: $viewModel.personaModelDraft) {
                Text(Strings.personaNoPreference).tag(ChatModel.ID?.none)
                ForEach(presenter.personaModelChoices) { model in
                    Text(presenter.personaModelTitle(model)).tag(ChatModel.ID?.some(model.id))
                }
            }
            Picker(Strings.personaEffort, selection: $viewModel.personaLevelDraft) {
                Text(Strings.personaNoPreference).tag(ThinkingLevelKind?.none)
                ForEach(ThinkingLevelKind.allCases, id: \.self) { level in
                    Text(level.title).tag(ThinkingLevelKind?.some(level))
                }
            }
            ListEditorButtons(
                saveTitle: isEditing ? Strings.savePersonaChanges : Strings.addPersona,
                canSave: presenter.canSavePersona,
                isEditing: isEditing,
                saveAction: presenter.savePersonaAction,
                cancelAction: presenter.cancelPersonaEditAction
            )
        } footer: {
            VStack(alignment: .leading, spacing: HearthSpacing.s8) {
                Text(Strings.personasFooter)
                ListEditorError(message: viewModel.personaEdit.error)
            }
        }
    }

    /// One persona: its name over the start of its instructions and what it prefers.
    private func personaRow(_ persona: Persona) -> some View {
        let preferences = presenter.personaPreferences(persona)
        return SavedItemRow(
            name: persona.name,
            detail: persona.instructions,
            caption: preferences,
            accessibilityValue: [persona.firstLine, preferences].filter { !$0.isEmpty }.joined(separator: ", "),
            accessibilityHint: Strings.personaEditHint,
            editAction: { presenter.editPersonaAction(persona.id) }
        )
    }
}
