import Foundation
import HearthDomain

// The saved prompts in the composer: typing a slash offers them, and choosing one writes it out, once any blanks
// it has are filled in.
extension ChatPresenter {
    /// The saved prompts that match what is being written, which is none unless it is a slash and part of a name.
    var promptMatches: [SavedPrompt] {
        PromptMatcher().matches(for: viewModel.draft, in: dependencies.promptStore.prompts)
    }

    /// Whether the menu says there are no saved prompts yet: only for a slash alone, so that a slash typed for
    /// another reason is left in peace once a second letter follows it.
    var isPromptHintShown: Bool {
        viewModel.draft == String(PromptMatcher.trigger) && dependencies.promptStore.prompts.isEmpty
    }

    /// What is being written changed: the menu of saved prompts opens while any match it and closes once none does.
    /// A menu closed by a click elsewhere stays closed until the next letter.
    func draftChangedAction() {
        if !promptMatches.isEmpty || isPromptHintShown {
            viewModel.openDropdown = .prompts
        } else if viewModel.openDropdown == .prompts {
            viewModel.openDropdown = nil
        }
    }

    /// Closes the menu and puts a saved prompt's text in the composer, in place of whatever was written. A prompt
    /// with blanks to ask for opens the sheet that asks for them instead, and what was written stays until Insert.
    func choosePromptAction(_ prompt: SavedPrompt) {
        viewModel.openDropdown = nil
        let names = PromptBlanks().names(in: prompt.text)
        guard names.isEmpty else {
            viewModel.promptBlanks = PromptBlanksRequest(text: prompt.text, fields: names.map { PromptBlankField(name: $0) })
            return
        }
        viewModel.draft = filled(prompt.text, with: [:])
    }

    /// Chooses the first saved prompt on offer, as Return does while the menu is open.
    ///
    /// - Returns: Whether there was one to choose.
    func chooseFirstPromptAction() -> Bool {
        guard viewModel.openDropdown == .prompts, let first = promptMatches.first else {
            return false
        }
        choosePromptAction(first)
        return true
    }

    /// Puts the menu of saved prompts away, as Escape does, leaving what was written as it is.
    ///
    /// - Returns: Whether the menu was open.
    func closePromptsAction() -> Bool {
        guard viewModel.openDropdown == .prompts else {
            return false
        }
        viewModel.openDropdown = nil
        return true
    }

    /// Puts the chosen prompt in the composer with its blanks filled as the sheet has them, and closes the sheet.
    /// A blank left empty is filled with nothing.
    func insertPromptBlanksAction(_ fields: [PromptBlankField]) {
        guard let request = viewModel.promptBlanks else {
            return
        }
        // The ends of each value are trimmed: a space left after a word, or a line break pasted in with it, is not meant.
        let written = fields.map { ($0.id, $0.value.trimmingCharacters(in: .whitespacesAndNewlines)) }
        let values = Dictionary(written, uniquingKeysWith: { first, _ in first })
        viewModel.draft = filled(request.text, with: values)
        viewModel.promptBlanks = nil
    }

    /// Keeps what has been written in the blanks so far, for a sheet that is shown again to start from.
    func promptBlanksChangedAction(_ fields: [PromptBlankField]) {
        viewModel.promptBlanks?.fields = fields
    }

    /// Closes the sheet that asks for a prompt's blanks, leaving what was written in the composer as it was.
    func cancelPromptBlanksAction() {
        viewModel.promptBlanks = nil
    }

    /// A prompt's text with its blanks filled: the date and time as the user's locale writes them, the clipboard
    /// only if the text asks for it, and the rest from the values given.
    private func filled(_ text: String, with values: [String: String]) -> String {
        let blanks = PromptBlanks()
        // The clipboard is read only for a prompt that asks for it, as reading it tells the user something was pasted.
        let clipboard = blanks.usesClipboard(in: text) ? dependencies.clipboard.text() ?? "" : ""
        return blanks.filling(text, with: values, builtIns: PromptBlanks.BuiltIns(now: dependencies.now(), clipboard: clipboard))
    }
}
