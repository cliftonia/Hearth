import SwiftUI

/// The model's reasoning, folded away until asked for.
struct ThinkingSection: View {
    private static let dotDiameter: CGFloat = 7
    private static let dotSpacing: CGFloat = 7
    private static let quoteBarWidth: CGFloat = 2

    let thinking: String
    let seconds: Int?
    let isActive: Bool

    @State private var isExpanded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: HearthSpacing.s8) {
            Button(action: { isExpanded.toggle() }, label: {
                HStack(spacing: Self.dotSpacing) {
                    Circle()
                        .fill(HearthColor.pine)
                        .frame(width: Self.dotDiameter, height: Self.dotDiameter)
                        .opacity(isActive ? 0.35 : 1)
                        .animation(isActive && !reduceMotion ? .easeInOut(duration: 0.7).repeatForever(autoreverses: true) : .default, value: isActive)
                    Text(title)
                        .font(.hearth(.footnote))
                        .foregroundStyle(HearthColor.mute)
                    Image(systemName: "chevron.right")
                        .font(.hearth(.caption2).weight(.semibold))
                        .foregroundStyle(HearthColor.mute)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            })
            .buttonStyle(.plain)
            .accessibilityLabel(title)
            .accessibilityValue(isExpanded ? Strings.expanded : Strings.collapsed)
            if isExpanded {
                Text(thinking.trimmingCharacters(in: .whitespacesAndNewlines))
                    .font(.hearth(.footnote))
                    .foregroundStyle(HearthColor.mute)
                    .padding(.leading, HearthSpacing.s12)
                    .overlay(alignment: .leading) {
                        Rectangle().fill(HearthColor.line).frame(width: Self.quoteBarWidth)
                    }
            }
        }
        .animation(.snappy, value: isExpanded)
    }

    /// "Thinking…" while it lasts, then how long it took.
    private var title: String {
        if isActive {
            return Strings.thinking
        }
        guard let seconds, seconds > 1 else {
            return Strings.thoughtBriefly
        }
        return Strings.thought(seconds: seconds)
    }
}

/// A pulsing dot shown until the first of a reply arrives. With Reduce Motion on it holds still.
struct WritingIndicator: View {
    @State private var isPulsing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Circle()
            .fill(HearthColor.pine)
            .frame(width: HearthSize.statusDot, height: HearthSize.statusDot)
            .scaleEffect(reduceMotion ? 1 : (isPulsing ? 1.25 : 0.75))
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.6).repeatForever(autoreverses: true), value: isPulsing)
            .onAppear { isPulsing = true }
            .accessibilityLabel(Strings.writing)
    }
}
