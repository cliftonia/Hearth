import HearthDomain
import SwiftUI

/// What Return does in the composer's field, from a hardware keyboard and on a Mac.
@MainActor
struct ComposerKeys {
    let presenter: ChatPresenter
    /// Called as Return sends a message, so that the composer can mark it as it marks a press of its button.
    let sentAction: () -> Void

    /// Return from a hardware keyboard: sends what is written, keeping the keyboard, unless Shift is held, when the
    /// field starts a new line as usual. A reply on its way is not stopped by it.
    func returnKeyAction(modifiers: EventModifiers) -> KeyPress.Result {
        switch ComposerReturnKey.outcome(modifiers: modifiers, canSend: presenter.viewModel.canSend, isStreaming: presenter.viewModel.isStreaming) {
        case .newLine:
            return .ignored
        case .send:
            // With the saved prompts on offer, Return takes the first of them and sends nothing yet.
            guard !presenter.chooseFirstPromptAction() else {
                return .handled
            }
            sentAction()
            Task { await presenter.primaryAction() }
            return .handled
        case .nothing:
            return .handled
        }
    }

    /// On a Mac, where the field hears Return before the app does: what was written before Return is put back, and
    /// sent if it can be. Shift-Return's line break is kept.
    ///
    /// - Returns: Whether the change was Return's line break, and so was dealt with here.
    func lineBreakTypedAction(from old: String, to new: String) -> Bool {
        guard MacWindow.isUsed, !Keyboard.isShiftHeld,
              ComposerReturnKey.isReturnPressed(from: old, to: new, isReturnHeld: Keyboard.isReturnHeld) else { return false }
        // Whether or not it is sent, nothing that was written is lost: a selection Return replaced comes back too.
        presenter.viewModel.draft = old
        _ = returnKeyAction(modifiers: [])
        return true
    }
}
