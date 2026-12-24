import GameController
import UIKit

/// The on-screen keyboard, for the moments when no view holds the focus that keeps it up.
enum Keyboard {
    /// Puts the keyboard away, whichever field holds it.
    @MainActor
    static func dismiss() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    /// Whether Shift is held on a hardware keyboard at this moment, for a field that is told what was typed and not
    /// which keys typed it. With no keyboard to ask, it is not.
    @MainActor static var isShiftHeld: Bool {
        guard let keys = GCKeyboard.coalesced?.keyboardInput else { return false }
        return [GCKeyCode.leftShift, .rightShift].contains { keys.button(forKeyCode: $0)?.isPressed == true }
    }

    /// Whether Return or Enter is held on a hardware keyboard at this moment, which tells a line break that was typed
    /// from one that was pasted. With no keyboard to ask, it is not known, and `nil`.
    @MainActor static var isReturnHeld: Bool? {
        guard let keys = GCKeyboard.coalesced?.keyboardInput else { return nil }
        return [GCKeyCode.returnOrEnter, .keypadEnter].contains { keys.button(forKeyCode: $0)?.isPressed == true }
    }
}
