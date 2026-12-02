import SwiftUI

/// The glowing orb at the heart of a conversation. It breathes faster the busier things are, and swells with the
/// wearer's voice while it listens. With Reduce Motion on it holds still.
struct WatchOrb: View {
    private static let diameter: CGFloat = 76
    private static let haloDiameter: CGFloat = 104

    let state: WatchVoiceStateKind
    /// How loud the wearer's voice is, from 0 to 1.
    let level: Double

    @State private var isExpanded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle()
                .fill(WatchColor.pine.opacity(0.14))
                .frame(width: Self.haloDiameter, height: Self.haloDiameter)
                .scaleEffect(breath(1.08, 0.92) + voice * 0.25)
            Circle()
                .fill(RadialGradient(colors: WatchColor.orb, center: UnitPoint(x: 0.35, y: 0.3), startRadius: 2, endRadius: 66))
                .frame(width: Self.diameter, height: Self.diameter)
                .scaleEffect(breath(1.04, 0.97) + voice * 0.12)
        }
        .frame(width: Self.haloDiameter, height: Self.haloDiameter)
        .saturation(isAtRest ? 0.15 : 1)
        .opacity(isAtRest ? 0.6 : 1)
        .animation(reduceMotion ? nil : .easeInOut(duration: breathDuration).repeatForever(autoreverses: true), value: isExpanded)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: level)
        .animation(.easeInOut(duration: 0.3), value: state)
        .onAppear { isExpanded = true }
        .onChange(of: state) {
            // Restart the breathing so the new pace takes hold.
            isExpanded.toggle()
        }
        .accessibilityHidden(true)
    }

    private var isAtRest: Bool {
        state == .muted || state == .unavailable
    }

    /// How much the wearer's voice adds to the orb's size.
    private var voice: CGFloat {
        state == .listening && !reduceMotion ? level : 0
    }

    /// A layer's scale at the top or bottom of a breath, or at rest when motion is reduced.
    private func breath(_ expanded: CGFloat, _ contracted: CGFloat) -> CGFloat {
        guard !reduceMotion else {
            return 1
        }
        return isExpanded ? expanded : contracted
    }

    /// The seconds one breath in or out takes.
    private var breathDuration: Double {
        switch state {
        case .listening:
            1.6
        case .connecting, .thinking:
            0.5
        case .speaking:
            0.9
        case .muted, .unavailable:
            3
        }
    }
}
