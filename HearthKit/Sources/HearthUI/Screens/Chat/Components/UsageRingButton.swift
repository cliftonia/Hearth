import HearthDomain
import SwiftUI

/// A round button in the chat's bar that shows how full the fullest of the cloud plan's limits is: a ring drawn round
/// to that share, with the number inside it. It opens the usage sheet. It is drawn as the other round buttons of the
/// bar are, and is the same size.
struct UsageRingButton: View {
    private static let fullPercent: CGFloat = 100
    /// Where a ring starts: at the top, as a clock's hand does.
    private static let startAngle = Angle.degrees(-90)
    /// How far the number may shrink to stay inside the ring.
    private static let leastNumberScale: CGFloat = 0.7

    /// How full the fullest limit is, from 0 to 100; `nil` until the service has answered.
    let percent: Int?
    let action: () -> Void

    var body: some View {
        let isNearlySpent = (percent ?? 0) >= CloudUsage.nearlySpentPercent
        Button(action: action) {
            ZStack {
                Circle()
                    .stroke(HearthColor.line, lineWidth: HearthSize.usageRingLine)
                Circle()
                    .trim(from: 0, to: CGFloat(percent ?? 0) / Self.fullPercent)
                    .stroke(
                        isNearlySpent ? HearthColor.danger : HearthColor.pine,
                        style: StrokeStyle(lineWidth: HearthSize.usageRingLine, lineCap: .round)
                    )
                    .rotationEffect(Self.startAngle)
                Text(verbatim: percent.map(String.init) ?? Strings.usageRingUnknown)
                    .font(.hearth(.caption2, weight: .semibold))
                    .monospacedDigit()
                    .iconGlyphSize()
                    .lineLimit(1)
                    .minimumScaleFactor(Self.leastNumberScale)
                    .foregroundStyle(HearthColor.ink)
                    .padding(.horizontal, HearthSize.usageRingLine + HearthSpacing.s2)
            }
            // The ring is drawn down the middle of its line, so it is set in by half the line's width.
            .padding(HearthSize.usageRingLine / 2)
            .frame(width: HearthSize.usageRing, height: HearthSize.usageRing)
            .frame(width: HearthSize.glassButton, height: HearthSize.glassButton)
            .contentShape(Circle())
            .hoverHighlight(Circle())
        }
        .buttonStyle(.plain)
        .glassSurface(Circle())
        .animation(.snappy, value: percent)
        // The number is heard as the button's value, in words.
        .accessibilityLabel(Strings.usageRingLabel)
        .accessibilityValue(percent.map { Strings.usageRingValue(number: $0) } ?? "")
        .largeContentLabel(Strings.usageRingLabel, systemImage: "gauge.with.dots.needle.33percent")
    }
}
