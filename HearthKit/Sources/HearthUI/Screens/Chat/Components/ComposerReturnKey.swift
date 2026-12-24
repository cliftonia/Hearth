import SwiftUI

/// What Return from a hardware keyboard does in the composer.
enum ComposerReturnKey {
    enum OutcomeKind: Equatable {
        /// The field starts a new line, as Return does on the on-screen keyboard.
        case newLine
        /// What is written is sent.
        case send
        /// Nothing: there is nothing to send, or a reply is still on its way.
        case nothing
    }

    /// Shift-Return starts a new line; Return alone sends when there is something to send and no reply is on its way.
    nonisolated static func outcome(modifiers: EventModifiers, canSend: Bool, isStreaming: Bool) -> OutcomeKind {
        if modifiers.contains(.shift) {
            return .newLine
        }
        return canSend && !isStreaming ? .send : .nothing
    }

    /// Whether a change to what is written was Return being pressed in a field that takes the key for itself.
    ///
    /// While the keyboard says Return is held, it was if the change left one line break more than there was, which
    /// is so whether the line break was added to the text or took the place of a selection. Otherwise, with no
    /// keyboard to ask or one whose word comes after the field's, a change that is one line break and nothing else
    /// is still taken for Return, so that Return never fails to send for want of the keyboard's word.
    nonisolated static func isReturnPressed(from old: String, to new: String, isReturnHeld: Bool?) -> Bool {
        if isReturnHeld == true {
            return new.count { $0.isNewline } == old.count { $0.isNewline } + 1
        }
        return isLoneLineBreakAdded(from: old, to: new)
    }

    /// Whether what is written changed by one line break and nothing else.
    nonisolated static func isLoneLineBreakAdded(from old: String, to new: String) -> Bool {
        guard new.count == old.count + 1 else { return false }
        let shared = zip(old, new).prefix { $0 == $1 }.count
        let added = new.index(new.startIndex, offsetBy: shared)
        return new[added].isNewline && new[new.index(after: added)...] == old[old.index(old.startIndex, offsetBy: shared)...]
    }
}
