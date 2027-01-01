import Foundation

// The personas: their page in the settings, why one could not be kept, and choosing one for a chat.
// swiftlint:disable line_length
extension Strings {
    static let personas = String(localized: "personas.title", defaultValue: "Personas", bundle: .module)
    static let persona = String(localized: "personas.one", defaultValue: "Persona", bundle: .module)
    static let personasNone = String(localized: "settings.personas.none", defaultValue: "None", bundle: .module)
    static let noPersona = String(localized: "personas.noPersona", defaultValue: "No persona", bundle: .module)
    static let personaChooserLabel = String(localized: "personas.chooser", defaultValue: "Persona for this chat", bundle: .module)
    static let personaName = String(localized: "personas.name", defaultValue: "Name", bundle: .module)
    static let personaNamePlaceholder = String(localized: "personas.namePlaceholder", defaultValue: "Name, for example: Code reviewer", bundle: .module)
    static let personaInstructions = String(localized: "personas.instructions", defaultValue: "Instructions", bundle: .module)
    static let personaInstructionsPlaceholder = String(localized: "personas.instructionsPlaceholder", defaultValue: "The role to take on, for example: Review code for bugs first, then for clarity", bundle: .module)
    static let personaModel = String(localized: "personas.model", defaultValue: "Model", bundle: .module)
    static let personaEffort = String(localized: "personas.effort", defaultValue: "Effort", bundle: .module)
    static let personaNoPreference = String(localized: "personas.noPreference", defaultValue: "No preference", bundle: .module)
    static let addPersona = String(localized: "personas.add", defaultValue: "Add persona", bundle: .module)
    static let savePersonaChanges = String(localized: "personas.saveChanges", defaultValue: "Save changes", bundle: .module)
    static let personasFooter = String(localized: "personas.footer", defaultValue: "Choose a persona for a new chat from the + menu. The chat is given its instructions, and switches to its model and effort if you chose any. A chat keeps the persona it began with, even if you change or delete it here. Personas stay on this device.", bundle: .module)
    static let noPersonas = String(localized: "personas.none", defaultValue: "No personas are saved yet.", bundle: .module)
    static let personaEditHint = String(localized: "personas.editHint", defaultValue: "Changes this persona", bundle: .module)
    static let personaNameMissing = String(localized: "personas.error.nameMissing", defaultValue: "Give the persona a name.", bundle: .module)
    static let personaInstructionsMissing = String(localized: "personas.error.instructionsMissing", defaultValue: "Write the persona's instructions.", bundle: .module)
    static let personaNameTaken = String(localized: "personas.error.nameTaken", defaultValue: "Another persona already has that name.", bundle: .module)
    static let personaNotSaved = String(localized: "personas.error.notSaved", defaultValue: "The persona could not be saved.", bundle: .module)
    static let personaNotDeleted = String(localized: "personas.error.notDeleted", defaultValue: "The persona could not be deleted.", bundle: .module)

    static func personasSaved(number: Int) -> String {
        String(localized: "settings.personas.saved", defaultValue: "\(number) saved", bundle: .module)
    }

    static func personasListFooter(number: Int) -> String {
        String(localized: "personas.listFooter", defaultValue: "Up to \(number) personas. Tap one to change it, or delete one with Edit.", bundle: .module)
    }

    static func personaNameTooLong(number: Int) -> String {
        String(localized: "personas.error.nameTooLong", defaultValue: "A name can be up to \(number) characters.", bundle: .module)
    }

    static func personaInstructionsTooLong(number: Int) -> String {
        String(localized: "personas.error.instructionsTooLong", defaultValue: "Instructions can be up to \(number) characters.", bundle: .module)
    }

    static func personasFull(number: Int) -> String {
        String(localized: "personas.error.full", defaultValue: "There is room for \(number) personas. Delete one to add another.", bundle: .module)
    }

    static func chatPersona(_ name: String) -> String {
        String(localized: "personas.chatUses", defaultValue: "Persona \(name)", bundle: .module)
    }

    static func personaModelUnavailable(_ name: String) -> String {
        String(localized: "personas.modelUnavailable", defaultValue: "\(name) (not available)", bundle: .module)
    }
}
// swiftlint:enable line_length
