import SwiftUI
@testable import HearthUI
import Testing
import UIKit

/// Return from a hardware keyboard in the composer, and the colours drawn while Increase Contrast is on.
@MainActor
struct KeyboardAndContrastTests {
    @Test(arguments: [
        (modifiers: EventModifiers(), canSend: true, isStreaming: false, outcome: ComposerReturnKey.OutcomeKind.send),
        (modifiers: EventModifiers.shift, canSend: true, isStreaming: false, outcome: .newLine),
        (modifiers: EventModifiers.shift, canSend: false, isStreaming: false, outcome: .newLine),
        (modifiers: EventModifiers(), canSend: false, isStreaming: false, outcome: .nothing),
        (modifiers: EventModifiers(), canSend: true, isStreaming: true, outcome: .nothing)
    ])
    func `Return sends and Shift-Return starts a new line`(
        _ example: (modifiers: EventModifiers, canSend: Bool, isStreaming: Bool, outcome: ComposerReturnKey.OutcomeKind)
    ) {
        let outcome = ComposerReturnKey.outcome(modifiers: example.modifiers, canSend: example.canSend, isStreaming: example.isStreaming)

        #expect(outcome == example.outcome)
    }

    @Test(arguments: [
        (old: "Hello", new: "Hello\n", isReturnHeld: Bool?.some(true), isPressed: true),
        (old: "Hello there", new: "Hello\n there", isReturnHeld: true, isPressed: true),
        (old: "", new: "\n", isReturnHeld: true, isPressed: true),
        // Return took the place of the selected "world".
        (old: "hello world", new: "hello \n", isReturnHeld: true, isPressed: true),
        (old: "Hello", new: "Hello!", isReturnHeld: true, isPressed: false),
        (old: "Hello", new: "Hello\n\n", isReturnHeld: true, isPressed: false),
        (old: "Hello\n", new: "Hello", isReturnHeld: true, isPressed: false),
        // The keyboard's word may come late: one line break and nothing else is still taken for Return.
        (old: "Hello", new: "Hello\n", isReturnHeld: false, isPressed: true),
        (old: "hello world", new: "hello \n", isReturnHeld: false, isPressed: false),
        // With no keyboard to ask, the same.
        (old: "Hello", new: "Hello\n", isReturnHeld: nil, isPressed: true),
        (old: "Hello there", new: "Hello\n there", isReturnHeld: nil, isPressed: true),
        (old: "hello world", new: "hello \n", isReturnHeld: nil, isPressed: false),
        (old: "Hello", new: "Jello\n", isReturnHeld: nil, isPressed: false),
        (old: "Hello", new: "Hello\n\n", isReturnHeld: nil, isPressed: false)
    ])
    func `a line break is Return while the keyboard says Return is held, or when it is the only change`(
        _ example: (old: String, new: String, isReturnHeld: Bool?, isPressed: Bool)
    ) {
        let isPressed = ComposerReturnKey.isReturnPressed(from: example.old, to: example.new, isReturnHeld: example.isReturnHeld)

        #expect(isPressed == example.isPressed)
    }

    @Test(arguments: [
        (style: UIUserInterfaceStyle.light, contrast: UIAccessibilityContrast.normal, hex: UInt32(0x111111)),
        (style: .dark, contrast: .normal, hex: 0x222222),
        (style: .light, contrast: .high, hex: 0x333333),
        (style: .dark, contrast: .high, hex: 0x444444)
    ])
    func `a colour with stronger variants draws them while Increase Contrast is on`(
        _ example: (style: UIUserInterfaceStyle, contrast: UIAccessibilityContrast, hex: UInt32)
    ) {
        let traits = UITraitCollection { traits in
            traits.userInterfaceStyle = example.style
            traits.accessibilityContrast = example.contrast
        }

        let hex = Color.hex(for: traits, lightHex: 0x111111, darkHex: 0x222222, highContrast: (light: 0x333333, dark: 0x444444))

        #expect(hex == example.hex)
    }

    @Test func `a colour without stronger variants keeps its own while Increase Contrast is on`() {
        let traits = UITraitCollection { traits in
            traits.userInterfaceStyle = .dark
            traits.accessibilityContrast = .high
        }

        #expect(Color.hex(for: traits, lightHex: 0x111111, darkHex: 0x222222, highContrast: nil) == 0x222222)
    }
}
