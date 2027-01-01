import SwiftUI

/// One of the small buttons in the row under a message.
struct MessageActionButton: View {
    let systemImage: String
    let label: String
    /// The symbol's colour: quiet, unless the button shows something as switched on.
    var tint = HearthColor.mute
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            MessageActionGlyph(systemImage: systemImage, tint: tint)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .largeContentLabel(label, systemImage: systemImage)
    }
}

/// The symbol of a small quiet button under a message, at the size and with the room every such button has: drawn
/// by the buttons themselves and by the menu that stands among them.
struct MessageActionGlyph: View {
    let systemImage: String
    var tint = HearthColor.mute

    var body: some View {
        Image(systemName: systemImage)
            .font(.hearth(.footnote))
            .iconGlyphSize()
            .foregroundStyle(tint)
            .frame(size: HearthSize.messageAction)
            .minimumHitTarget()
            .hoverHighlight(Capsule())
    }
}

/// Steps back and forth through the versions of a message, with the place of the one shown between the arrows.
struct VersionStepper: View {
    private static let disabledOpacity = 0.35

    /// The place of the version shown, counting from zero.
    let index: Int
    let count: Int
    /// Whether stepping is possible at this moment; the arrows are dimmed when it is not.
    var isEnabled = true
    /// The model that wrote the version shown, named quietly after its place where the versions are by more than one.
    var modelName: String?
    /// Steps by the given number of versions: one for the next, minus one for the one before.
    let stepAction: (Int) -> Void

    var body: some View {
        HStack(spacing: 0) {
            arrow(systemImage: "chevron.left", label: Strings.previousVersion, offset: -1, isAtEnd: index == 0)
            // The place is never shortened. The model's name stands beside it only where there is room for all of
            // it; VoiceOver reads the name either way.
            ViewThatFits(in: .horizontal) {
                place(modelName.map { "\(index + 1)/\(count) · \($0)" } ?? "\(index + 1)/\(count)")
                place("\(index + 1)/\(count)")
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(positionLabel)
            arrow(systemImage: "chevron.right", label: Strings.nextVersion, offset: 1, isAtEnd: index == count - 1)
        }
    }

    /// The place read out in full, with the model that wrote the version where it is named.
    private var positionLabel: String {
        guard let modelName else {
            return Strings.versionPosition(number: index + 1, total: count)
        }
        return Strings.versionPosition(number: index + 1, total: count, model: modelName)
    }

    /// The words between the arrows, on one line and at their full width.
    private func place(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.hearth(.footnote).monospacedDigit())
            .iconGlyphSize()
            .foregroundStyle(HearthColor.mute)
            .lineLimit(1)
            .fixedSize()
    }

    private func arrow(systemImage: String, label: String, offset: Int, isAtEnd: Bool) -> some View {
        MessageActionButton(systemImage: systemImage, label: label) {
            Haptics.play(.selection)
            stepAction(offset)
        }
        .disabled(isAtEnd || !isEnabled)
        .opacity(isAtEnd || !isEnabled ? Self.disabledOpacity : 1)
    }
}
