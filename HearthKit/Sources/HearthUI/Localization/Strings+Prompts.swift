import Foundation

// The saved prompts: their page in the settings, and why one could not be kept.
// swiftlint:disable line_length
extension Strings {
    static let prompts = String(localized: "prompts.title", defaultValue: "Saved prompts", bundle: .module)
    static let promptsNone = String(localized: "settings.prompts.none", defaultValue: "None", bundle: .module)
    static let promptName = String(localized: "prompts.name", defaultValue: "Name", bundle: .module)
    static let promptNamePlaceholder = String(localized: "prompts.namePlaceholder", defaultValue: "Name, for example: Summarise", bundle: .module)
    static let promptText = String(localized: "prompts.text", defaultValue: "Prompt", bundle: .module)
    static let promptTextPlaceholder = String(localized: "prompts.textPlaceholder", defaultValue: "What to write, for example: Summarise this in three short points", bundle: .module)
    static let addPrompt = String(localized: "prompts.add", defaultValue: "Add prompt", bundle: .module)
    static let savePromptChanges = String(localized: "prompts.saveChanges", defaultValue: "Save changes", bundle: .module)
    static let promptsEmptyHint = String(localized: "prompts.emptyHint", defaultValue: "No saved prompts yet. Add one in Settings, under Saved prompts.", bundle: .module)
    static let promptsFooter = String(localized: "prompts.footer", defaultValue: "Type / in a chat to choose a saved prompt, and keep typing to narrow the list by name. Saved prompts stay on this device.", bundle: .module)
    static let noPrompts = String(localized: "prompts.none", defaultValue: "No prompts are saved yet.", bundle: .module)
    static let promptEditHint = String(localized: "prompts.editHint", defaultValue: "Changes this prompt", bundle: .module)
    static let promptNameMissing = String(localized: "prompts.error.nameMissing", defaultValue: "Give the prompt a name.", bundle: .module)
    static let promptTextMissing = String(localized: "prompts.error.textMissing", defaultValue: "Write what the prompt says.", bundle: .module)
    static let promptNameTaken = String(localized: "prompts.error.nameTaken", defaultValue: "Another prompt already has that name.", bundle: .module)
    static let promptNotSaved = String(localized: "prompts.error.notSaved", defaultValue: "The prompt could not be saved.", bundle: .module)
    static let promptNotDeleted = String(localized: "prompts.error.notDeleted", defaultValue: "The prompt could not be deleted.", bundle: .module)
    static let promptBlanksHelp = String(localized: "prompts.blanks.help", defaultValue: "Write {{topic}} for a blank Hearth asks you to fill in. {{date}}, {{time}} and {{clipboard}} are filled in for you.", bundle: .module)
    static let promptBlanksTitle = String(localized: "prompts.blanks.title", defaultValue: "Fill in the blanks", bundle: .module)
    static let promptBlanksInsert = String(localized: "prompts.blanks.insert", defaultValue: "Insert", bundle: .module)
    static let promptBlanksFooter = String(localized: "prompts.blanks.footer", defaultValue: "A blank left empty is filled with nothing.", bundle: .module)

    static func promptsSaved(number: Int) -> String {
        String(localized: "settings.prompts.saved", defaultValue: "\(number) saved", bundle: .module)
    }

    static func promptsListFooter(number: Int) -> String {
        String(localized: "prompts.listFooter", defaultValue: "Up to \(number) prompts. Tap one to change it, or delete one with Edit.", bundle: .module)
    }

    static func promptNameTooLong(number: Int) -> String {
        String(localized: "prompts.error.nameTooLong", defaultValue: "A name can be up to \(number) characters.", bundle: .module)
    }

    static func promptTextTooLong(number: Int) -> String {
        String(localized: "prompts.error.textTooLong", defaultValue: "A prompt can be up to \(number) characters.", bundle: .module)
    }

    static func promptsFull(number: Int) -> String {
        String(localized: "prompts.error.full", defaultValue: "There is room for \(number) prompts. Delete one to add another.", bundle: .module)
    }
}
// swiftlint:enable line_length
