import Foundation
import HearthDomain
import os

// The personas page: the list, and the fields that add a persona or change the one tapped.
extension SettingsPresenter {
    var personas: [Persona] { dependencies.personaStore.personas }

    /// "3 saved", or "None".
    var personasStatus: String {
        personas.isEmpty ? Strings.personasNone : Strings.personasSaved(number: personas.count)
    }

    /// Whether the name and the instructions both hold something, so that there is a persona to keep.
    var canSavePersona: Bool {
        Self.isFilled(viewModel.personaNameDraft, viewModel.personaInstructionsDraft)
    }

    /// The models a persona can prefer: those the server offers, and before them the one the persona being changed
    /// already prefers if the server no longer lists it, so that saving another change does not quietly drop it.
    var personaModelChoices: [ChatModel] {
        let offered = dependencies.modelStore.models
        guard let preferred = viewModel.personaModelDraft, !offered.contains(where: { $0.id == preferred }) else {
            return offered
        }
        return [ChatModel(id: preferred)] + offered
    }

    /// How a model is named among the choices: by its name, with a word saying so when the server does not offer it.
    func personaModelTitle(_ model: ChatModel) -> String {
        dependencies.modelStore.model(for: model.id) == nil ? Strings.personaModelUnavailable(model.displayName) : model.displayName
    }

    /// What a persona's row says beneath its name: the model and the effort it prefers, where it prefers any.
    func personaPreferences(_ persona: Persona) -> String {
        [persona.modelID.map { ChatModel(id: $0).displayName }, persona.thinkingLevel?.title].compactMap(\.self).joined(separator: " · ")
    }

    /// Keeps what the fields hold, as a new persona or as the one being changed, and empties them. A persona that
    /// cannot be kept stays in the fields, with the reason beneath them.
    func savePersonaAction() async {
        let draft = PersonaDraft(
            name: viewModel.personaNameDraft,
            instructions: viewModel.personaInstructionsDraft,
            modelID: viewModel.personaModelDraft,
            thinkingLevel: viewModel.personaLevelDraft
        )
        await saveEntry(in: \.personaEdit, message: Self.message, clear: clearPersonaDraft) { id throws(PersonaRefusalKind) in
            try await dependencies.personaStore.save(draft, as: id)
        }
    }

    /// Puts a persona in the fields, to be changed.
    func editPersonaAction(_ id: Persona.ID) {
        guard let persona = personas.first(where: { $0.id == id }) else {
            return
        }
        viewModel.personaEdit = ListEditState(editingID: id)
        viewModel.personaNameDraft = persona.name
        viewModel.personaInstructionsDraft = persona.instructions
        viewModel.personaModelDraft = persona.modelID
        viewModel.personaLevelDraft = persona.thinkingLevel
    }

    /// Empties the fields, leaving a persona that was being changed as it was.
    func cancelPersonaEditAction() {
        endEdit(in: \.personaEdit, clear: clearPersonaDraft)
    }

    /// Deletes a persona. If it was the one being changed, the fields are emptied. Chats that use it keep their copy.
    func deletePersonaAction(_ id: Persona.ID) async {
        await deleteEntry(id, in: \.personaEdit, failure: Strings.personaNotDeleted, clear: clearPersonaDraft) {
            try await dependencies.personaStore.delete(id)
        }
    }

    private func clearPersonaDraft() {
        viewModel.personaNameDraft = ""
        viewModel.personaInstructionsDraft = ""
        viewModel.personaModelDraft = nil
        viewModel.personaLevelDraft = nil
    }

    /// Why a persona was not kept, said to the user.
    private static func message(for refusal: PersonaRefusalKind) -> String {
        switch refusal {
        case .emptyName:
            Strings.personaNameMissing
        case .nameTooLong:
            Strings.personaNameTooLong(number: PersonaRules.maximumNameLength)
        case .emptyInstructions:
            Strings.personaInstructionsMissing
        case .instructionsTooLong:
            Strings.personaInstructionsTooLong(number: PersonaRules.maximumInstructionsLength)
        case .duplicateName:
            Strings.personaNameTaken
        case .full:
            Strings.personasFull(number: PersonaRules.maximumCount)
        case .notStored:
            Strings.personaNotSaved
        }
    }
}
